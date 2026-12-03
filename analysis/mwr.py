"""Money-weighted return (MWR): the XIRR of the money you put in and took out.

Time-weighted return (in dbt) asks "how good were the investments?". Money-weighted return asks
"how did MY money do?", so it rewards or punishes the timing of deposits. They differ when you
added a lot of money just before a rise (MWR > TWR) or just before a fall (MWR < TWR).

XIRR: find the annual rate r where the present value of every cash flow is zero:
    sum( flow_i / (1 + r) ** (days_i / 365) ) = 0
From the investor's side: deposits are negative (money out of your pocket), withdrawals are
positive, and today's portfolio value is a final positive flow, as if you sold everything.

Usage:
    python analysis/mwr.py             # compute from the warehouse and save marts.portfolio_mwr
    python analysis/mwr.py --selftest  # check against Microsoft Excel's published XIRR example
"""

from __future__ import annotations

import argparse
from datetime import date

import duckdb
from scipy.optimize import brentq

DB_PATH = "warehouse/portfolio.duckdb"


def xirr(flows: list[tuple[date, float]]) -> float:
    """Annualised internal rate of return for dated cash flows, same convention as Excel's XIRR."""
    t0 = min(d for d, _ in flows)

    def npv(rate: float) -> float:
        return sum(cf / (1 + rate) ** ((d - t0).days / 365.0) for d, cf in flows)

    # brentq needs a bracket where npv changes sign; -99% to +1000% a year covers anything sane.
    return brentq(npv, -0.99, 10.0)


def selftest() -> None:
    # The example from Microsoft's XIRR documentation: Excel returns 0.373362535 (37.34%).
    flows = [(date(2008, 1, 1), -10000), (date(2008, 3, 1), 2750), (date(2008, 10, 30), 4250),
             (date(2009, 2, 15), 3250), (date(2009, 4, 1), 2750)]
    r = xirr(flows)
    assert abs(r - 0.373362535) < 1e-6, r
    print(f"selftest OK: xirr = {r:.9f} (Excel: 0.373362535)")


def main() -> None:
    con = duckdb.connect(DB_PATH)
    rows = con.execute("""
        select calendar_date, external_flow_aud, total_value_aud
        from marts.fct_portfolio_daily
        order by calendar_date
    """).fetchall()
    flows = [(d, -float(f)) for d, f, _ in rows if f != 0]   # deposits -> negative
    end_date, _, end_value = rows[-1]
    flows.append((end_date, float(end_value)))                # cash out at today's value
    mwr = xirr(flows)

    twr_row = con.execute("""
        select cumulative_twr, (select min(calendar_date) from marts.fct_returns_daily)
        from marts.fct_returns_daily order by calendar_date desc limit 1
    """).fetchall()[0]
    twr_total, start = twr_row
    years = (end_date - start).days / 365.0
    twr_annual = (1 + twr_total) ** (1 / years) - 1

    con.execute("""
        create or replace table marts.portfolio_mwr as
        select ?::date as as_of_date, ?::double as mwr_annualised, ?::double as twr_annualised,
               ?::double as twr_cumulative
    """, [end_date, mwr, twr_annual, twr_total])
    con.close()
    print(f"As of {end_date}: MWR (XIRR) {mwr:.2%} a year | TWR {twr_annual:.2%} a year "
          f"({twr_total:.2%} cumulative)")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--selftest", action="store_true")
    if ap.parse_args().selftest:
        selftest()
    else:
        main()
