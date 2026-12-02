-- Business rule: every date with a US-dollar amount has an RBA rate within 5 days before it.
-- The ASOF join will always find SOME earlier rate; this test catches when that rate is too old
-- to trust (e.g. the FX file stopped updating).
with usd_dates as (
    select trade_date as d from {{ ref('stg_trades') }} where currency = 'USD'
    union
    select movement_date from {{ ref('stg_cash_movements') }} where currency = 'USD'
),

nearest as (
    select u.d, fx.rate_date
    from usd_dates u
    asof left join {{ ref('stg_fx_rates') }} fx
        on u.d >= fx.rate_date
)

select *
from nearest
where rate_date is null
   or d - rate_date > 5
