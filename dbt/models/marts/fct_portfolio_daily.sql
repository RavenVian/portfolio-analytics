-- One row per calendar day: what the whole portfolio is worth in AUD, and how much money you
-- put in or took out that day. This is the input to every return calculation.
--
--   total_value_aud = holdings (units x price, in AUD) + AUD cash + USD cash converted to AUD
--   external_flow_aud = deposits (+) and withdrawals (-) only. Dividends, fees and trades just
--   move value around INSIDE the portfolio, so they are not external flows.

with holdings as (

    select
        p.calendar_date,
        sum(p.quantity_held * px.close_aud)                         as holdings_value_aud
    from {{ ref('int_positions_daily') }} p
    join {{ ref('int_prices_daily') }} px
        on p.ticker = px.ticker
       and p.calendar_date = px.calendar_date
    group by p.calendar_date

),

cash as (

    select
        c.calendar_date,
        sum(case when c.currency = 'AUD' then c.cash_balance end)   as cash_aud_balance,
        sum(case when c.currency = 'USD' then c.cash_balance end)   as cash_usd_balance
    from {{ ref('int_cash_daily') }} c
    group by c.calendar_date

),

fx as (

    -- latest RBA rate on or before each calendar day
    select cal.calendar_date, r.usd_per_aud
    from {{ ref('int_calendar') }} cal
    asof left join {{ ref('stg_fx_rates') }} r
        on cal.calendar_date >= r.rate_date

),

flows as (

    select movement_date as calendar_date, sum(signed_amount_aud) as external_flow_aud
    from {{ ref('stg_cash_movements') }}
    where is_external_flow
    group by movement_date

)

select
    cal.calendar_date,
    cal.financial_year,
    cast(coalesce(h.holdings_value_aud, 0) as decimal(18,2))        as holdings_value_aud,
    coalesce(c.cash_aud_balance, 0)                                 as cash_aud,
    coalesce(c.cash_usd_balance, 0)                                 as cash_usd,
    fx.usd_per_aud,
    cast(coalesce(c.cash_aud_balance, 0)
         + coalesce(c.cash_usd_balance, 0) / fx.usd_per_aud as decimal(18,2)) as cash_value_aud,
    cast(coalesce(h.holdings_value_aud, 0)
         + coalesce(c.cash_aud_balance, 0)
         + coalesce(c.cash_usd_balance, 0) / fx.usd_per_aud as decimal(18,2)) as total_value_aud,
    cast(coalesce(f.external_flow_aud, 0) as decimal(18,2))         as external_flow_aud
from {{ ref('int_calendar') }} cal
left join holdings h on cal.calendar_date = h.calendar_date
left join cash c     on cal.calendar_date = c.calendar_date
left join fx         on cal.calendar_date = fx.calendar_date
left join flows f    on cal.calendar_date = f.calendar_date
