"""Download the public market data a real portfolio needs: daily closes and daily AUD/USD rates.

Writes two CSVs to data/real/ (git-ignored), in the same columns as the synthetic generator:
    prices.csv    date, ticker, close, currency      (Yahoo Finance daily closes, via yfinance)
    fx_rates.csv  date, usd_per_aud                   (RBA table F11.1, 4pm AEST, A$1 = USD)

Only ticker symbols are sent to Yahoo; nothing about the account. Usage:
    python ingest/fetch_market_data.py --start 2026-03-01 --asx FUEL IVV NDQ --us AAPL NVDA TSM
"""

from __future__ import annotations

import argparse
import io
import urllib.request
from datetime import date, timedelta
from pathlib import Path

import pandas as pd

RBA_F11_URL = "https://www.rba.gov.au/statistics/tables/csv/f11.1-data.csv"
OUT_DIR = Path("data/real")


def fetch_fx(start: str) -> pd.DataFrame:
    """RBA F11.1 daily AUD/USD (US dollars per 1 AUD), the convention the whole project uses."""
    req = urllib.request.Request(RBA_F11_URL, headers={"User-Agent": "portfolio-analytics"})
    text = urllib.request.urlopen(req, timeout=60).read().decode("utf-8-sig")
    # The file has ~10 header rows of metadata; data rows start with a dd-Mon-yyyy date.
    rows = [line for line in text.splitlines() if line[:2].isdigit()]
    df = pd.read_csv(io.StringIO("\n".join(rows)), header=None, usecols=[0, 1],
                     names=["date", "usd_per_aud"])
    df["date"] = pd.to_datetime(df["date"], format="%d-%b-%Y").dt.date
    df = df.dropna()
    return df[df["date"] >= date.fromisoformat(start)].reset_index(drop=True)


def fetch_prices(start: str, asx: list[str], us: list[str]) -> pd.DataFrame:
    """Daily closes from Yahoo Finance. ASX tickers carry Yahoo's .AX suffix."""
    import yfinance as yf

    symbols = {f"{t}.AX": (t, "AUD") for t in asx} | {t: (t, "USD") for t in us}
    end = (date.today() + timedelta(days=1)).isoformat()
    raw = yf.download(list(symbols), start=start, end=end, auto_adjust=False,
                      progress=False, group_by="ticker")
    frames = []
    for symbol, (ticker, currency) in symbols.items():
        closes = raw[symbol]["Close"].dropna()
        if closes.empty:
            raise SystemExit(f"No prices returned for {symbol}: check the ticker symbol.")
        frames.append(pd.DataFrame({"date": closes.index.date, "ticker": ticker,
                                    "close": closes.round(4).values, "currency": currency}))
    return pd.concat(frames, ignore_index=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--start", required=True, help="first date, e.g. 2026-03-01")
    ap.add_argument("--asx", nargs="*", default=[], help="ASX tickers without .AX")
    ap.add_argument("--us", nargs="*", default=[], help="US tickers")
    args = ap.parse_args()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    fx = fetch_fx(args.start)
    fx.to_csv(OUT_DIR / "fx_rates.csv", index=False)
    prices = fetch_prices(args.start, args.asx, args.us)
    prices.to_csv(OUT_DIR / "prices.csv", index=False)
    print(f"Wrote {len(fx)} FX rates ({fx['date'].min()} to {fx['date'].max()}) and "
          f"{len(prices)} prices for {prices['ticker'].nunique()} tickers to {OUT_DIR}")
