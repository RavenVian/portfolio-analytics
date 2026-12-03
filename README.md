# Portfolio Analytics Engine

End-to-end analytics for an ASX + US share portfolio: daily positions, FIFO tax parcels with the
CGT discount, time- and money-weighted returns in AUD, and a currency-vs-price split. Built with
Python, DuckDB and dbt, and tested so the numbers reconcile to broker statements to the cent.

> **Status: starter (week 1).** The raw layer and `stg_trades` are built and tested.
> The full plan, data model and logic specs are in the project brief doc.

## Quick start

```bash
python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
make setup     # install dependencies
make all       # generate synthetic data -> load into DuckDB -> dbt build (models + tests)
```

Expected: `Done. PASS=120 WARN=0 ERROR=0` (16 models + 100 data tests + 4 unit tests), then the
money-weighted return check: `selftest OK: xirr = 0.373362534 (Excel: 0.373362535)`.

Open the dashboard (overview, holdings, tax parcels, currency vs price):

```bash
make app
```

Explore the warehouse:

```bash
python -c "import duckdb; print(duckdb.connect('warehouse/portfolio.duckdb').sql('select * from staging.stg_trades limit 5'))"
```

## Using your own data

1. Export your trade history and cash transactions from your broker.
2. Write `ingest/adapt_<broker>.py` that renames the export's columns to match the schemas in
   `ingest/load.py` and saves `trades.csv` and `cash_movements.csv` to `data/real/`.
3. Add real `prices.csv` and `fx_rates.csv` (RBA daily rates, USD per AUD) to `data/real/`.
4. Copy the month-end holdings and cash from your broker statements into
   `data/real/broker_statements.csv` (columns: statement_date, line_type POSITION/CASH, ticker,
   currency, quantity, cash_balance). The reconciliation tests check every model against these.
5. `make load SOURCE=real && make build`

`data/real/` is git-ignored: real financial data never gets committed.

## Layout

| Path | What lives there |
| --- | --- |
| `ingest/` | Synthetic data generator and the DuckDB loader |
| `dbt/models/staging/` | One cleaned model per raw table (all four done) |
| `dbt/models/intermediate/` | Positions, cash, lots, FIFO matches (weeks 2–3) |
| `dbt/models/marts/` | Gains, portfolio value, returns (weeks 3–4) |
| `dbt/tests/` | Business-rule SQL tests (a test passes when it returns zero rows) |
| `analysis/` | Money-weighted return (XIRR) in Python (week 4) |
| `app/` | Streamlit dashboard (week 5) |

## Conventions

- Positions and tax use the **trade date**, not settlement date.
- FX: RBA convention, **USD per 1 AUD**; AUD = USD / usd_per_aud, at the rate on or before each transaction.
- Money columns are `DECIMAL`, never `DOUBLE`.
- The synthetic data's brokerage, prices and dividends are invented for testing only.

Not financial or tax advice.
