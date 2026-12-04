# Portfolio Analytics Engine

**An end-to-end pipeline (Python, DuckDB, dbt, SQL) that turns raw ASX and US share trades into
FIFO tax parcels, CGT-discounted gains and time- and money-weighted returns in AUD, and
reconciles every month-end to the broker statement to the cent.**

**[Live dashboard](https://raven-portfolio-analytics.streamlit.app/)** · **[dbt docs and lineage graph](https://ravenvian.github.io/portfolio-analytics/)** · [One-page write-up](docs/writeup.md)

![Dashboard overview](docs/dashboard.png)

> The public repo and dashboard run on a **synthetic** portfolio (4 tickers, Jan 2024 to Nov 2026,
> 97 trades). The pipeline is built to run on real broker exports locally; real data never leaves the laptop.

## Three findings (synthetic portfolio)

1. **One stock was the biggest drag.** The portfolio's time-weighted return is −2.5%, against
   IVV's −1.2% over the same dates. NVDA alone lost about $2,700 (realised plus unrealised) after
   an 86% price fall, more than every other holding's gains combined. Money-weighted return
   (−0.6% a year) beats time-weighted (−0.9% a year), so the steady monthly deposits landed at
   slightly better than average prices.
2. **The falling Australian dollar added 4.2% to every US holding, whatever the share price did.**
   The AUD slipped from 0.680 to 0.653 US cents, so each US dollar held became worth 4.2% more in
   AUD. That cushioned NVDA's −86% price fall and added to TSM's +287%.
   `fct_return_attribution` splits this out per ticker and financial year, and a test proves the
   two parts multiply back to the AUD return within 1e-6.
3. **Losses outweighed gains in two of three tax years, and the order of operations matters.**
   FY2025 and FY2026 show net capital losses (−$461 and −$933). Under ATO rules these are carried
   forward and applied *before* the 50% discount, so they wipe out FY2027's +$420 net gain
   instead of halving it first.

## How it works

```mermaid
flowchart LR
    subgraph sources["Sources (CSV)"]
        T[trades] --- C[cash movements] --- P[prices] --- F[RBA FX rates] --- B[broker statements]
    end
    sources -->|ingest/load.py| RAW[(DuckDB raw)]
    RAW --> STG["staging<br/>typed, signed, AUD via ASOF join"]
    STG --> INT["intermediate<br/>calendar, daily prices, positions,<br/>cash, FIFO lots and matches"]
    INT --> MART["marts<br/>portfolio value, realised and<br/>unrealised gains, TWR, attribution"]
    MART --> APP[Streamlit dashboard]
    MART --> MWR["analysis/mwr.py<br/>XIRR with scipy"]
    B -.reconciliation tests.-> INT
```

- **FIFO without loops.** Every lot and every sale gets a range on a running count of units
  (`sum() over (partition by ticker order by trade_date)`). A sale uses whichever lots its range
  overlaps, and the overlap length is the units matched. It's two window functions and one join
  ([`int_lot_matches.sql`](dbt/models/intermediate/int_lot_matches.sql)).
- **Reconciliation to the cent.** The broker statements are an independent record of holdings
  and cash. Tests compare them with the model on every month-end: units exactly, cash within $0.01.
- **Money stays `DECIMAL` until the marts**, in trade currency for reconciling and AUD (RBA rate on
  the transaction date) for tax and returns.

## Tests

`make all` runs **120 checks: 16 models built, 100 data tests and 4 unit tests, all passing**,
then checks the XIRR implementation against Microsoft Excel's published example.

| Kind | Examples |
| --- | --- |
| Reconciliation | positions and cash match every broker statement date; open lots = current holdings |
| Business rules | no negative positions or cash; every sale fully matched; no lot oversold; cost base conserved; prices never > 5 days stale; every USD date has an FX rate |
| Maths identities | product of daily TWR factors = cumulative TWR; (1 + price)(1 + FX) = 1 + AUD return |
| Unit tests (dbt 1.8+) | FIFO buy 10, buy 5, sell 12; a sale spanning three lots; CGT at exactly 12 months vs 12 months and a day; deposit on a flat day = 0% return |
| Generic | unique, not_null, accepted_values and relationships on every key |

A nightly GitHub Actions run rebuilds everything from scratch and runs every check.

## Run it

```bash
python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
make setup     # install dependencies
make all       # synthetic data -> DuckDB -> dbt build (models + tests) -> MWR
make app       # dashboard at http://localhost:8501
make docs      # dbt docs and lineage graph
```

Expected: `Done. PASS=120 WARN=0 ERROR=0`, then `selftest OK: xirr = 0.373362534 (Excel: 0.373362535)`.

### Using your own data

1. Write `ingest/adapt_<broker>.py` to rename your broker export's columns to the schemas in
   `ingest/load.py`, and save `trades.csv` and `cash_movements.csv` to `data/real/`.
2. Add `prices.csv` and `fx_rates.csv` (RBA daily rates, USD per AUD) to `data/real/`.
3. Copy month-end holdings and cash from your statements into `data/real/broker_statements.csv`
   (statement_date, line_type POSITION/CASH, ticker, currency, quantity, cash_balance).
4. `make load SOURCE=real && make build && make mwr`

`data/real/` is git-ignored: real financial data never gets committed.

## Conventions

- Positions and tax use the **trade date**, not the settlement date.
- FX follows the RBA convention, **USD per 1 AUD**: AUD = USD / usd_per_aud, at the rate on or
  before each transaction.
- **FIFO** parcel matching by default. The ATO also allows specific parcel identification if
  records support it.
- CGT discount: the sale must be **after** the 12-month anniversary (the ATO excludes the purchase
  and sale days).

## Limitations

- The IVV benchmark is a **price** return (the closes exclude distributions), so it slightly
  understates IVV's total return.
- Franking credits, US withholding tax and wash-sale rules are not modelled yet.
- The synthetic data's brokerage, prices and dividends are invented for testing.
- This is analysis, not financial or tax advice.

## Layout

| Path | What lives there |
| --- | --- |
| `ingest/` | Synthetic data generator and the DuckDB loader |
| `dbt/models/staging/` | One cleaned model per raw table |
| `dbt/models/intermediate/` | Calendar, daily prices, positions, cash, FIFO lots and matches |
| `dbt/models/marts/` | Portfolio value, realised and unrealised gains, returns, attribution |
| `dbt/tests/` | Business-rule and reconciliation SQL tests (pass = zero rows returned) |
| `analysis/` | Money-weighted return (XIRR) in Python |
| `app/` | Streamlit dashboard |
| `.github/workflows/` | Nightly rebuild and test run; dbt docs publishing |
