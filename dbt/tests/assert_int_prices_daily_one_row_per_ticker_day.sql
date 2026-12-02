-- Grain check: one row per (ticker, calendar_date). A fan-out here would multiply holdings value.
select ticker, calendar_date, count(*) as n
from {{ ref('int_prices_daily') }}
group by ticker, calendar_date
having count(*) > 1
