-- Business rule: you can never hold fewer than zero units (no short selling in this account).
-- A negative here means a sell was loaded without its buy, or a split/ticker change was missed.
select *
from {{ ref('int_positions_daily') }}
where quantity_held < 0
