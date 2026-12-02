-- RECONCILIATION: on every statement date, units held per ticker match the broker EXACTLY.
--
-- A full outer join catches both kinds of mistake:
--   - the statement shows a holding we don't have (a trade is missing from our data), and
--   - we show a holding the statement doesn't (a sell is missing, or a buy is duplicated).
-- Any returned row is a mismatch.

with statement_positions as (

    select statement_date, ticker, quantity
    from {{ ref('stg_broker_statements') }}
    where line_type = 'POSITION'

),

statement_dates as (

    select distinct statement_date from {{ ref('stg_broker_statements') }}

),

our_positions as (

    select p.calendar_date as statement_date, p.ticker, p.quantity_held as quantity
    from {{ ref('int_positions_daily') }} p
    join statement_dates d
        on p.calendar_date = d.statement_date
    where p.quantity_held <> 0

)

select
    coalesce(s.statement_date, o.statement_date)        as statement_date,
    coalesce(s.ticker, o.ticker)                        as ticker,
    s.quantity                                          as statement_quantity,
    o.quantity                                          as our_quantity
from statement_positions s
full outer join our_positions o
    on s.statement_date = o.statement_date
   and s.ticker = o.ticker
where s.quantity is distinct from o.quantity
