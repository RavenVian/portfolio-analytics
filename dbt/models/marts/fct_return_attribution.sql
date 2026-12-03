-- One row per ticker per Australian financial year: how much of the AUD return came from the
-- share price and how much from the exchange rate.
--
-- For a US stock, an Australian investor's return compounds two things:
--     1 + R_AUD = (1 + R_USD price) x (1 + R_FX)
--     R_FX = usd_per_aud_start / usd_per_aud_end - 1
-- If the AUD falls from 0.68 to 0.64 US cents, every US dollar you own is worth more AUD:
-- 0.68 / 0.64 - 1 = +6.25%, even if the share price didn't move. For ASX tickers R_FX is 0.
--
-- Period: from the last day of the previous financial year (or the first price, if later) to
-- the last day of this one in the data.

with prices as (

    select
        p.ticker,
        p.currency,
        p.calendar_date,
        c.financial_year,
        cast(p.close as double)                                     as close_local,
        cast(p.usd_per_aud as double)                               as usd_per_aud
    from {{ ref('int_prices_daily') }} p
    join {{ ref('int_calendar') }} c
        on p.calendar_date = c.calendar_date

),

year_ends as (

    select ticker, currency, financial_year,
           max(calendar_date) as end_date, min(calendar_date) as first_date
    from prices
    group by ticker, currency, financial_year

),

periods as (

    select
        ticker,
        currency,
        financial_year,
        -- start at the previous year's close if we have it, otherwise the first price
        coalesce(lag(end_date) over (partition by ticker order by financial_year), first_date) as start_date,
        end_date
    from year_ends

)

select
    pr.ticker,
    pr.financial_year,
    pr.currency,
    pr.start_date,
    pr.end_date,
    e.close_local / s.close_local - 1                                as local_price_return,
    case when pr.currency = 'AUD' then 0
         else s.usd_per_aud / e.usd_per_aud - 1 end                 as currency_return,
    (e.close_local / e.usd_per_aud) / (s.close_local / s.usd_per_aud) - 1 as total_aud_return
from periods pr
join prices s on pr.ticker = s.ticker and pr.start_date = s.calendar_date
join prices e on pr.ticker = e.ticker and pr.end_date = e.calendar_date
