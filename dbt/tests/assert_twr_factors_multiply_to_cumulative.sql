-- Check the running-product trick: multiplying every daily (1 + r) by hand must give the final
-- cumulative TWR. Done here with a plain aggregate instead of the window, as an independent route.
with by_hand as (
    select exp(sum(ln(1 + daily_return))) - 1 as twr from {{ ref('fct_returns_daily') }}
),
model as (
    select cumulative_twr as twr from {{ ref('fct_returns_daily') }}
    order by calendar_date desc limit 1
)
select b.twr as by_hand, m.twr as model
from by_hand b, model m
where abs(b.twr - m.twr) > 1e-9
