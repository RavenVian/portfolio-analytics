"""Portfolio Analytics dashboard (Streamlit).

Four tabs, results first: Overview (value, TWR vs IVV, drawdown), Holdings, Tax parcels
(gains by financial year), and Currency vs price (return attribution).

Runs on the synthetic portfolio. If the warehouse doesn't exist yet (e.g. a fresh Streamlit
Community Cloud deploy), it builds it first by running the same pipeline as `make all`.

    streamlit run app/streamlit_app.py
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import altair as alt
import duckdb
import pandas as pd
import streamlit as st

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / "warehouse" / "portfolio.duckdb"

# Reference categorical palette, fixed order: portfolio is always slot 1, IVV always slot 2.
PORTFOLIO, BENCHMARK = "#257de0", "#f47230"
PRICE, CURRENCY = "#257de0", "#00b894"

st.set_page_config(page_title="Portfolio Analytics", page_icon="📈", layout="wide")


@st.cache_resource(show_spinner="Building the warehouse from synthetic data (first run only)…")
def ensure_warehouse() -> None:
    """Run the pipeline once if there's no warehouse: generate -> load -> dbt build -> MWR."""
    if DB.exists():
        return
    # Each step runs from the same folder as in the Makefile. dbt must run from inside dbt/,
    # because profiles.yml points at ../warehouse/portfolio.duckdb relative to that folder.
    steps = [
        ([sys.executable, "ingest/generate_synthetic.py"], ROOT),
        ([sys.executable, "ingest/load.py", "--source", "synthetic"], ROOT),
        ([sys.executable, "-m", "dbt.cli.main", "build", "--profiles-dir", "."], ROOT / "dbt"),
        ([sys.executable, "analysis/mwr.py"], ROOT),
    ]
    try:
        for cmd, cwd in steps:
            subprocess.run(cmd, cwd=cwd, check=True)
    except Exception:
        # Don't leave a half-built warehouse behind, or the next visit would skip the build.
        DB.unlink(missing_ok=True)
        raise


@st.cache_data(ttl=3600)
def q(sql: str) -> pd.DataFrame:
    with duckdb.connect(str(DB), read_only=True) as con:
        return con.execute(sql).df()


def pct(x: float) -> str:
    return f"{x:+.2%}"


ensure_warehouse()

returns = q("select * from marts.fct_returns_daily order by calendar_date")
value = q("select * from marts.fct_portfolio_daily order by calendar_date")
mwr = q("select * from marts.portfolio_mwr")
latest = returns.iloc[-1]
as_of = pd.to_datetime(latest["calendar_date"]).date()

st.title("Portfolio Analytics Engine")
st.caption(f"Synthetic ASX + US portfolio · as of {as_of:%d %b %Y} · all values in AUD · "
           "analysis, not tax advice")

overview, holdings, tax, attribution = st.tabs(["Overview", "Holdings", "Tax parcels", "Currency vs price"])

# --- Overview -----------------------------------------------------------------------------
with overview:
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Portfolio value", f"${value.iloc[-1]['total_value_aud']:,.0f}")
    c2.metric("Time-weighted return", pct(latest["cumulative_twr"]),
              f"{pct(latest['cumulative_twr'] - latest['ivv_cumulative_return'])} vs IVV")
    c3.metric("Money-weighted return (p.a.)", pct(mwr.iloc[0]["mwr_annualised"]))
    c4.metric("Max drawdown", pct(returns["drawdown"].min()))

    st.subheader("Cumulative return: portfolio (TWR) vs IVV")
    long = returns.melt(id_vars="calendar_date", value_vars=["cumulative_twr", "ivv_cumulative_return"],
                        var_name="series", value_name="return")
    long["series"] = long["series"].map({"cumulative_twr": "Portfolio (TWR)",
                                         "ivv_cumulative_return": "IVV (price return)"})
    hover = alt.selection_point(fields=["calendar_date"], nearest=True, on="pointerover", empty=False)
    base = alt.Chart(long).encode(
        x=alt.X("calendar_date:T", title=None),
        y=alt.Y("return:Q", title=None, axis=alt.Axis(format="%")),
        color=alt.Color("series:N", title=None, legend=alt.Legend(orient="top"),
                        scale=alt.Scale(domain=["Portfolio (TWR)", "IVV (price return)"],
                                        range=[PORTFOLIO, BENCHMARK])),
    )
    lines = base.mark_line(strokeWidth=2)
    points = base.mark_circle(size=64).encode(
        opacity=alt.condition(hover, alt.value(1), alt.value(0)),
        tooltip=[alt.Tooltip("calendar_date:T", title="Date"), "series:N",
                 alt.Tooltip("return:Q", format="+.2%", title="Return")],
    ).add_params(hover)
    rule = alt.Chart(long).mark_rule(color="gray", opacity=0.4).encode(
        x="calendar_date:T").transform_filter(hover)
    st.altair_chart(lines + points + rule, width="stretch")
    st.caption("TWR strips out the effect of deposits. IVV closes exclude distributions, "
               "so the benchmark is a price return.")

    st.subheader("Drawdown")
    dd = alt.Chart(returns).mark_area(color=PORTFOLIO, opacity=0.35, line={"color": PORTFOLIO, "strokeWidth": 2}).encode(
        x=alt.X("calendar_date:T", title=None),
        y=alt.Y("drawdown:Q", title=None, axis=alt.Axis(format="%")),
        tooltip=[alt.Tooltip("calendar_date:T", title="Date"),
                 alt.Tooltip("drawdown:Q", format=".2%", title="Below peak")],
    )
    st.altair_chart(dd, width="stretch")

# --- Holdings -----------------------------------------------------------------------------
with holdings:
    h = q("""
        select p.ticker, p.market, p.quantity_held as units, px.close as price, px.currency,
               px.close_aud as price_aud, p.quantity_held * px.close_aud as value_aud
        from intermediate.int_positions_daily p
        join intermediate.int_prices_daily px using (ticker, calendar_date)
        where p.calendar_date = (select max(calendar_date) from intermediate.int_positions_daily)
          and p.quantity_held > 0
        order by value_aud desc
    """)
    last = value.iloc[-1]
    cash = pd.DataFrame([
        {"ticker": "Cash (AUD)", "value_aud": float(last["cash_aud"])},
        {"ticker": "Cash (USD)", "value_aud": float(last["cash_usd"]) / float(last["usd_per_aud"])},
    ])
    alloc = pd.concat([h[["ticker", "value_aud"]], cash], ignore_index=True)
    alloc["weight"] = alloc["value_aud"] / alloc["value_aud"].sum()
    st.subheader("Allocation")
    bars = alt.Chart(alloc).mark_bar(color=PORTFOLIO, cornerRadiusEnd=4).encode(
        y=alt.Y("ticker:N", sort="-x", title=None),
        x=alt.X("value_aud:Q", title="Value (AUD)", axis=alt.Axis(format="$,.0f")),
        tooltip=["ticker", alt.Tooltip("value_aud:Q", format="$,.2f", title="Value"),
                 alt.Tooltip("weight:Q", format=".1%", title="Weight")],
    )
    st.altair_chart(bars, width="stretch")
    st.subheader("Positions")
    st.dataframe(h, hide_index=True, width="stretch",
                 column_config={"value_aud": st.column_config.NumberColumn("Value (AUD)", format="dollar"),
                                "price_aud": st.column_config.NumberColumn("Price (AUD)", format="dollar")})

# --- Tax parcels --------------------------------------------------------------------------
with tax:
    st.subheader("Realised capital gains by financial year")
    fy = q("""
        select 'FY' || financial_year as financial_year,
               sum(gain_aud) filter (where gain_aud > 0)                       as gains,
               sum(gain_aud) filter (where gain_aud > 0 and discount_eligible) as discount_eligible_gains,
               -sum(gain_aud) filter (where gain_aud < 0)                      as losses,
               sum(gain_aud)                                                    as net_gross
        from marts.fct_realised_gains
        group by financial_year order by financial_year
    """).fillna(0)
    st.dataframe(fy, hide_index=True, width="stretch", column_config={
        c: st.column_config.NumberColumn(format="dollar") for c in fy.columns if c != "financial_year"})
    st.caption("Gross figures. The ATO applies capital losses first, then the 50% discount to "
               "eligible gains that remain. Analysis only, not tax advice.")
    st.subheader("Matched parcels (FIFO)")
    st.dataframe(q("select * from marts.fct_realised_gains order by sale_date, acquired_date"),
                 hide_index=True, width="stretch")
    st.subheader("Open parcels")
    st.dataframe(q("select * from marts.fct_unrealised_gains order by ticker, acquired_date"),
                 hide_index=True, width="stretch")

# --- Currency vs price attribution -----------------------------------------
with attribution:
    st.subheader("Where the AUD return came from: share price vs currency")
    attr = q("select * from marts.fct_return_attribution order by ticker, financial_year")
    tickers = st.multiselect("Tickers", sorted(attr["ticker"].unique()),
                             default=[t for t in ("NVDA", "TSM") if t in set(attr["ticker"])])
    sel = attr[attr["ticker"].isin(tickers)].copy()
    sel["period"] = sel["ticker"] + " FY" + sel["financial_year"].astype(str)
    parts = sel.melt(id_vars=["period"], value_vars=["local_price_return", "currency_return"],
                     var_name="component", value_name="return")
    parts["component"] = parts["component"].map({"local_price_return": "Share price (local)",
                                                 "currency_return": "Currency (AUD/USD)"})
    chart = alt.Chart(parts).mark_bar(cornerRadiusEnd=4).encode(
        y=alt.Y("period:N", title=None),
        yOffset="component:N",
        x=alt.X("return:Q", title=None, axis=alt.Axis(format="%")),
        color=alt.Color("component:N", title=None, legend=alt.Legend(orient="top"),
                        scale=alt.Scale(domain=["Share price (local)", "Currency (AUD/USD)"],
                                        range=[PRICE, CURRENCY])),
        tooltip=["period", "component", alt.Tooltip("return:Q", format="+.2%")],
    )
    st.altair_chart(chart, width="stretch")
    st.caption("(1 + price return) × (1 + currency return) = 1 + AUD return. A falling AUD "
               "makes US holdings worth more in AUD.")
    st.dataframe(sel.drop(columns="period"), hide_index=True, width="stretch")
