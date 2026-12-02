-- Business rule: no cash balance ever goes below zero (the account has no margin lending).
-- A negative balance means a deposit or FX conversion is missing, or a trade's cash was double-counted.
select *
from {{ ref('int_cash_daily') }}
where cash_balance < 0
