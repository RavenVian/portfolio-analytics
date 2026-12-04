# Portfolio Analytics Engine: one-page write-up

## The question

My trades are spread across ASX ETFs and US stocks, bought monthly over three years. My broker
shows today's balance, but it can't answer the questions I actually have. How much have I really
made in AUD, once deposits are stripped out? How much of my US return is the share price, and how
much is the exchange rate? What capital gain does each sale create, and which parcels qualify for
the 50% CGT discount? And can I trust the answers enough to put them on a tax return?

## What I built

A local, free, fully tested pipeline. Python loads broker exports, prices and RBA exchange rates
into DuckDB. Then 16 dbt models in three layers (staging, intermediate, marts) build daily
positions and cash, FIFO tax parcels, realised and unrealised gains, portfolio value, and
time-weighted returns with an IVV benchmark and currency attribution. Money-weighted return (XIRR)
is solved in Python with `scipy.optimize.brentq`. A Streamlit dashboard shows the results, and
GitHub Actions rebuilds and re-tests everything nightly on a synthetic portfolio. My real data
stays on my laptop.

## Three findings (synthetic portfolio)

1. **One stock drove the shortfall.** The time-weighted return was −2.5% against IVV's −1.2%.
   NVDA lost about $2,700 after an 86% price fall, more than all the other holdings gained.
2. **Currency quietly helped every US holding.** A 4% fall in the AUD
   (0.680 → 0.653 USD) added 4.2% to every US position in AUD terms.
3. **Tax order matters.** Two years of net capital losses carry forward and are applied before
   the 50% discount, which removes the third year's taxable gain entirely.

## What was hard

- **FIFO in pure SQL.** The obvious approach is a loop that walks each sale through the queue of
  open parcels. Instead, every lot and every sale gets a range on a running count of units, and a
  sale matches whichever lots its range overlaps. That's two window functions and a join, so it's
  set-based, deterministic and scales. Unit tests pin the edge cases: a sale spanning three lots,
  and a partial lot.
- **Reconciliation.** Matching the broker "to the cent" needed an independent source of truth.
  Month-end statements come from outside the model, and tests compare positions (exactly) and
  cash (within $0.01) on every statement date. Deliberately deleting one trade makes both tests
  fail and name the rows, which is the bug class that generic not-null tests never catch.
- **Two currencies, two purposes.** Every money column stays in trade currency for reconciling to
  the broker, and in AUD at the RBA rate on the transaction date for tax and returns. Keeping both
  until the marts avoids a whole class of rounding and conversion bugs.
- **CGT edge cases.** The ATO doesn't count the purchase or sale day, so exactly 12 months is
  *not* eligible for the discount, and losses apply before the discount. Both are encoded and
  unit-tested.

## What I'd do next

- **Real data:** a Moomoo adapter, then reconcile against real monthly statements.
- **Tax completeness:** franking credits on ASX distributions, US dividend withholding tax, and an
  ATO-style capital gains schedule per financial year.
- **At scale (100,000 customers instead of one):** partition every model by customer, make the
  daily models incremental, move from DuckDB to a warehouse such as Snowflake or BigQuery, and
  turn reconciliation into monitored data-quality alerts rather than a build failure.
