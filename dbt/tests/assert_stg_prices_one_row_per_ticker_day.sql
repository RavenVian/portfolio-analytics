-- Grain check: stg_prices has exactly one row per (ticker, price_date).
-- Every downstream join on price assumes this; a duplicate would silently double a holding's value.
select ticker, price_date, count(*) as n
from {{ ref('stg_prices') }}
group by ticker, price_date
having count(*) > 1
