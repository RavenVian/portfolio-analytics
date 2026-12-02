"""Load raw CSVs into DuckDB's `raw` schema. Idempotent: every run rebuilds the tables from scratch.

Usage:
    python ingest/load.py                 # synthetic data (default)
    python ingest/load.py --source real   # your own exports in data/real/

For real data, write a small adapter that renames your broker's export columns to the
ones below and saves trades.csv / cash_movements.csv into data/real/. Keep the column
names and types identical so every dbt model works unchanged.
"""

from __future__ import annotations

import argparse
from pathlib import Path

import duckdb

DB_PATH = Path("warehouse/portfolio.duckdb")

# table -> explicit column types (never let the CSV reader guess money or dates)
SCHEMAS = {
    "trades": {
        "trade_id": "VARCHAR", "trade_date": "DATE", "ticker": "VARCHAR", "market": "VARCHAR",
        "side": "VARCHAR", "quantity": "DECIMAL(18,4)", "price": "DECIMAL(18,4)",
        "currency": "VARCHAR", "brokerage": "DECIMAL(18,2)",
    },
    "cash_movements": {
        "movement_id": "VARCHAR", "date": "DATE", "type": "VARCHAR",
        "amount": "DECIMAL(18,2)", "currency": "VARCHAR", "ticker": "VARCHAR",
    },
    "prices": {"date": "DATE", "ticker": "VARCHAR", "close": "DECIMAL(18,4)", "currency": "VARCHAR"},
    "fx_rates": {"date": "DATE", "usd_per_aud": "DECIMAL(10,6)"},
    # Month-end broker statement lines, used only to reconcile. Loaded like the other raw files
    # (not as a dbt seed) because seeds are committed to git, and real statements must not be.
    "broker_statements": {
        "statement_date": "DATE", "line_type": "VARCHAR", "ticker": "VARCHAR", "currency": "VARCHAR",
        "quantity": "DECIMAL(18,4)", "cash_balance": "DECIMAL(18,2)",
    },
}


def load(source: str) -> None:
    src_dir = Path("data") / source
    DB_PATH.parent.mkdir(exist_ok=True)
    con = duckdb.connect(str(DB_PATH))
    con.execute("CREATE SCHEMA IF NOT EXISTS raw")
    for table, cols in SCHEMAS.items():
        path = src_dir / f"{table}.csv"
        if not path.exists():
            raise FileNotFoundError(f"Missing {path}. Run `make synthetic` or add your export.")
        col_spec = ", ".join(f"'{c}': '{t}'" for c, t in cols.items())
        con.execute(f"""
            CREATE OR REPLACE TABLE raw.{table} AS
            SELECT * FROM read_csv('{path.as_posix()}', header = true, columns = {{{col_spec}}})
        """)
        n = con.execute(f"SELECT count(*) FROM raw.{table}").fetchone()[0]
        print(f"raw.{table:<15} {n:>6} rows  <- {path}")
    con.close()


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", choices=["synthetic", "real"], default="synthetic")
    load(ap.parse_args().source)
