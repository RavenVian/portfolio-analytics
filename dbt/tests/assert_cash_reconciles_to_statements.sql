-- RECONCILIATION: on every statement date, cash per currency matches the broker within $0.01.
--
-- Why a one-cent tolerance and not exact? Brokers round each transaction to the cent, and a
-- stray half-cent of rounding can legitimately land on either side. Anything bigger than a cent
-- is a real missing or duplicated cash event.

with statement_cash as (

    select statement_date, currency, cash_balance
    from {{ ref('stg_broker_statements') }}
    where line_type = 'CASH'

)

select
    s.statement_date,
    s.currency,
    s.cash_balance                                      as statement_cash,
    c.cash_balance                                      as our_cash,
    c.cash_balance - s.cash_balance                     as difference
from statement_cash s
left join {{ ref('int_cash_daily') }} c
    on s.statement_date = c.calendar_date
   and s.currency = c.currency
where c.cash_balance is null
   or abs(c.cash_balance - s.cash_balance) > 0.01
