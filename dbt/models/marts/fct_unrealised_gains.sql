-- One row per lot that still has units you haven't sold: what those units cost, what they're
-- worth at the latest price, the paper gain, and the date they become eligible for the CGT
-- discount if sold.

with sold as (

    select lot_id, sum(matched_quantity) as sold_quantity
    from {{ ref('int_lot_matches') }}
    group by lot_id

),

latest_prices as (

    select ticker, calendar_date as valuation_date, close_aud
    from {{ ref('int_prices_daily') }}
    where calendar_date = (select max(calendar_date) from {{ ref('int_prices_daily') }})

),

open_lots as (

    select
        l.lot_id,
        l.ticker,
        l.acquired_date,
        l.quantity - coalesce(s.sold_quantity, 0)                   as open_quantity,
        -- the unsold units keep their share of the lot's cost base
        l.cost_base_aud * (l.quantity - coalesce(s.sold_quantity, 0)) / l.quantity as cost_base_aud
    from {{ ref('int_lots') }} l
    left join sold s
        on l.lot_id = s.lot_id
    where l.quantity - coalesce(s.sold_quantity, 0) > 0

)

select
    o.lot_id,
    o.ticker,
    o.acquired_date,
    o.open_quantity,
    p.valuation_date,
    p.close_aud,
    cast(o.cost_base_aud as decimal(18,2))                          as cost_base_aud,
    cast(o.open_quantity * p.close_aud as decimal(18,2))            as market_value_aud,
    cast(o.open_quantity * p.close_aud - o.cost_base_aud as decimal(18,2)) as unrealised_gain_aud,
    -- first day a sale would qualify for the discount (the day after the 12-month anniversary)
    cast(o.acquired_date + interval 12 month + interval 1 day as date)    as discount_eligible_date,
    p.valuation_date > o.acquired_date + interval 12 month          as discount_eligible_now
from open_lots o
join latest_prices p
    on o.ticker = p.ticker
