-- One row per calendar day, from the first day anything happened in the account to the last price.
-- Every daily model (positions, cash, portfolio value) joins to this spine, so weekends and
-- public holidays still get a row: a portfolio still has a value on a Saturday.

with bounds as (

    select
        least(
            (select min(trade_date) from {{ ref('stg_trades') }}),
            (select min(movement_date) from {{ ref('stg_cash_movements') }})
        )                                                   as start_date,
        (select max(price_date) from {{ ref('stg_prices') }}) as end_date

),

spine as (

    select cast(d as date) as calendar_date
    from bounds, range(bounds.start_date, bounds.end_date + interval 1 day, interval 1 day) as t(d)

),

trading_days as (

    select distinct price_date from {{ ref('stg_prices') }}

)

select
    s.calendar_date,
    -- A trading day is any day at least one held market published a close.
    t.price_date is not null                                     as is_trading_day,
    -- Australian financial year runs 1 July to 30 June and is named by the year it ENDS in:
    -- 15 Aug 2025 falls in FY2026.
    case when month(s.calendar_date) >= 7 then year(s.calendar_date) + 1
         else year(s.calendar_date) end                          as financial_year,
    dayofweek(s.calendar_date) in (0, 6)                         as is_weekend
from spine s
left join trading_days t
    on s.calendar_date = t.price_date
