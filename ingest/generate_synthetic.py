"""Generate a realistic, fully synthetic portfolio so the repo runs without real data.

Writes five CSVs to data/synthetic/ with the same columns your real loaders must produce:
    trades.csv, cash_movements.csv, prices.csv, fx_rates.csv, broker_statements.csv

broker_statements.csv plays the role of your monthly broker statements: the generator writes
down what it holds and how much cash it has at each month end, from its OWN running totals.
dbt never sees those totals, so the reconciliation tests compare two independent calculations.

The generator tracks cash per currency so balances never go negative, and never sells
more units than are held. Fixed seed = identical output every run.
"""

from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
import pandas as pd

SEED = 42
START, END = "2024-01-02", "2026-11-30"

# ticker -> (market, currency, starting price, annual drift, annual vol)
TICKERS = {
    "IVV": ("ASX", "AUD", 50.0, 0.10, 0.15),
    "NDQ": ("ASX", "AUD", 40.0, 0.14, 0.22),
    "NVDA": ("US", "USD", 50.0, 0.35, 0.50),
    "TSM": ("US", "USD", 100.0, 0.20, 0.35),
}


def brokerage(market: str, value: float) -> float:
    """ASX: $3 AUD or 0.03%, whichever is greater. US: flat USD 0.99. (Synthetic assumptions.)"""
    return round(max(3.0, 0.0003 * value), 2) if market == "ASX" else 0.99


def build(out_dir: Path) -> None:
    rng = np.random.default_rng(SEED)
    days = pd.bdate_range(START, END)

    # --- Prices: geometric random walk per ticker -----------------------------------
    price_rows = []
    closes: dict[str, pd.Series] = {}
    for t, (_, ccy, p0, mu, sigma) in TICKERS.items():
        shocks = rng.normal((mu - sigma**2 / 2) / 252, sigma / np.sqrt(252), len(days))
        series = pd.Series(np.round(p0 * np.exp(np.cumsum(shocks)), 2), index=days)
        closes[t] = series
        price_rows += [{"date": d.date(), "ticker": t, "close": c, "currency": ccy} for d, c in series.items()]

    # --- FX: USD per 1 AUD (RBA convention), mean-reverting around 0.66 ------------
    fx = [0.68]
    for _ in range(len(days) - 1):
        fx.append(fx[-1] + 0.05 * (0.66 - fx[-1]) + rng.normal(0, 0.004))
    fx_series = pd.Series(np.round(fx, 4), index=days)

    # --- Trades and cash ----------------------------------------------------------
    trades, cash = [], []
    bal = {"AUD": 0.0, "USD": 0.0}
    held = {t: 0 for t in TICKERS}
    tid = mid = 0

    def cash_event(date, typ, amount, ccy, ticker=None):
        nonlocal mid
        mid += 1
        bal[ccy] = round(bal[ccy] + amount, 2)
        cash.append({"movement_id": f"C{mid:05d}", "date": date, "type": typ,
                     "amount": round(amount, 2), "currency": ccy, "ticker": ticker})

    def trade(date, t, side, qty):
        nonlocal tid
        market, ccy = TICKERS[t][0], TICKERS[t][1]
        price = float(closes[t].loc[date])
        value = qty * price
        fee = brokerage(market, value)
        tid += 1
        trades.append({"trade_id": f"T{tid:05d}", "trade_date": date.date(), "ticker": t, "market": market,
                       "side": side, "quantity": qty, "price": price, "currency": ccy, "brokerage": fee})
        held[t] += qty if side == "BUY" else -qty
        # cash leg is derived from trades in dbt; track it here only to keep balances valid
        bal[ccy] = round(bal[ccy] + (-(value + fee) if side == "BUY" else value - fee), 2)

    statements = []

    def statement(date):
        """Snapshot holdings and cash the way a broker statement would: only non-zero positions."""
        for t, q in held.items():
            if q:
                statements.append({"statement_date": date, "line_type": "POSITION", "ticker": t,
                                   "currency": TICKERS[t][1], "quantity": q, "cash_balance": None})
        for ccy, b in bal.items():
            statements.append({"statement_date": date, "line_type": "CASH", "ticker": None,
                               "currency": ccy, "quantity": None, "cash_balance": b})

    month_starts = days.to_series().groupby([days.year, days.month]).first()
    month_ends = days.to_series().groupby([days.year, days.month]).last()
    for i, (d, month_end) in enumerate(zip(month_starts, month_ends)):
        cash_event(d.date(), "DEPOSIT", 1500.0, "AUD")
        # ASX ETFs every month
        for t in ("IVV", "NDQ"):
            qty = int(500 // closes[t].loc[d])
            if qty:
                trade(d, t, "BUY", qty)
        # US stocks every second month: convert AUD to USD first
        if i % 2 == 0:
            rate = float(fx_series.loc[d])
            aud_out = 450.0
            cash_event(d.date(), "FX_CONVERSION", -aud_out, "AUD")
            cash_event(d.date(), "FX_CONVERSION", round(aud_out * rate, 2), "USD")
            for t in ("NVDA", "TSM"):
                budget = bal["USD"] / 2 - 1
                qty = int(budget // closes[t].loc[d])
                if qty:
                    trade(d, t, "BUY", qty)
        # A few partial sells so FIFO has real work to do
        if i in (14, 22, 30):
            for t in ("NDQ", "NVDA"):
                qty = held[t] // 3
                if qty:
                    trade(d, t, "SELL", qty)
        # Quarterly ETF distributions
        if d.month in (1, 4, 7, 10) and i > 0:
            for t in ("IVV", "NDQ"):
                if held[t]:
                    cash_event(d.date(), "DIVIDEND", round(held[t] * closes[t].loc[d] * 0.004, 2), "AUD", t)
        # All of this month's activity happens on its first business day, so the month-end
        # statement is the state after it.
        statement(month_end.date())

    assert min(held.values()) >= 0, "generator oversold a position"
    assert min(bal.values()) >= 0, "generator overdrew cash"

    out_dir.mkdir(parents=True, exist_ok=True)
    pd.DataFrame(trades).to_csv(out_dir / "trades.csv", index=False)
    pd.DataFrame(cash).to_csv(out_dir / "cash_movements.csv", index=False)
    pd.DataFrame(price_rows).to_csv(out_dir / "prices.csv", index=False)
    pd.DataFrame({"date": [d.date() for d in days], "usd_per_aud": fx_series.values}).to_csv(
        out_dir / "fx_rates.csv", index=False)
    pd.DataFrame(statements).to_csv(out_dir / "broker_statements.csv", index=False)
    print(f"Wrote {len(trades)} trades, {len(cash)} cash movements, "
          f"{len(price_rows)} prices, {len(days)} FX rates, "
          f"{len(statements)} statement lines to {out_dir}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default="data/synthetic")
    build(Path(ap.parse_args().out))
