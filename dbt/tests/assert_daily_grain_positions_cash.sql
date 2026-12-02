-- Grain check: one row per ticker-day in positions and one per currency-day in cash.
select 'positions' as model, ticker as key, calendar_date, count(*) as n
from {{ ref('int_positions_daily') }}
group by ticker, calendar_date
having count(*) > 1

union all

select 'cash', currency, calendar_date, count(*)
from {{ ref('int_cash_daily') }}
group by currency, calendar_date
having count(*) > 1
