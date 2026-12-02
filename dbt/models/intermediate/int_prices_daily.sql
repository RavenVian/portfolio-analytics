-- One row per ticker per calendar day: the last known close (forward-filled over weekends and
-- holidays), in the ticker's own currency and in AUD.
--
-- Why forward-fill? A portfolio's value on Saturday is Friday's close. Without it, every
-- non-trading day would show the holding as worth nothing and TWR would swing wildly.
--
-- How: an ASOF join picks, for each calendar day, the latest price row ON OR BEFORE that day.
-- It does the job of a window-function "last non-null value" in one readable step.

with tickers as (

    select ticker, currency, min(price_date) as first_price_date
    from {{ ref('stg_prices') }}
    group by ticker, currency

),

ticker_days as (

    -- Start each ticker at its first price, so we never invent a price before one existed.
    select c.calendar_date, t.ticker, t.currency
    from {{ ref('int_calendar') }} c
    join tickers t
        on c.calendar_date >= t.first_price_date

),

with_price as (

    select
        td.*,
        p.price_date                                    as price_as_of,
        p.close
    from ticker_days td
    asof left join {{ ref('stg_prices') }} p
        on td.ticker = p.ticker
       and td.calendar_date >= p.price_date

),

with_fx as (

    select
        wp.*,
        fx.rate_date                                    as fx_as_of,
        fx.usd_per_aud                                  as fx_usd_per_aud
    from with_price wp
    asof left join {{ ref('stg_fx_rates') }} fx
        on wp.calendar_date >= fx.rate_date

)

select
    calendar_date,
    ticker,
    currency,
    close,
    price_as_of,
    calendar_date - price_as_of                         as price_age_days,
    case when currency = 'AUD' then 1.0 else fx_usd_per_aud end as usd_per_aud,
    -- AUD = USD / usd_per_aud (RBA quotes US dollars per 1 AUD)
    cast(close / case when currency = 'AUD' then 1.0 else fx_usd_per_aud end
         as decimal(18,4))                              as close_aud
from with_fx
