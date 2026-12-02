-- One row per ticker per calendar day: how many units you hold at the END of that day.
--
-- How: add up each day's signed trades (buys +, sells -), then take a running total over the
-- calendar. That running total is just a cumulative sum, like dragging =SUM($B$2:B2) down in Excel.
-- Positions use the TRADE date, not settlement: that's when ownership (and any capital gain) happens.

with daily_trades as (

    select
        trade_date,
        ticker,
        any_value(market)                               as market,
        any_value(currency)                             as currency,
        sum(signed_quantity)                            as quantity_traded
    from {{ ref('stg_trades') }}
    group by trade_date, ticker

),

tickers as (

    select ticker, any_value(market) as market, any_value(currency) as currency,
           min(trade_date) as first_trade_date
    from daily_trades
    group by ticker

),

ticker_days as (

    -- Every calendar day from the ticker's first trade onward, so non-trading days still get a row.
    select c.calendar_date, t.ticker, t.market, t.currency
    from {{ ref('int_calendar') }} c
    join tickers t
        on c.calendar_date >= t.first_trade_date

)

select
    td.calendar_date,
    td.ticker,
    td.market,
    td.currency,
    coalesce(dt.quantity_traded, 0)                     as quantity_traded,
    sum(coalesce(dt.quantity_traded, 0)) over (
        partition by td.ticker
        order by td.calendar_date
        rows between unbounded preceding and current row
    )                                                   as quantity_held
from ticker_days td
left join daily_trades dt
    on td.ticker = dt.ticker
   and td.calendar_date = dt.trade_date
