-- Business rule: quantities and prices are positive (direction lives in `side`), brokerage is never negative.
-- A singular test passes when it returns zero rows.
select *
from {{ ref('stg_trades') }}
where quantity <= 0
   or price <= 0
   or brokerage < 0
