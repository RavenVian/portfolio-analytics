-- One row per trade, typed and signed, with every money value in trade currency AND in AUD.
-- US amounts convert at the RBA rate on (or most recently before) the trade date: an ASOF join.

with trades as (

    select
        trade_id,
        trade_date,
        upper(trim(ticker))                         as ticker,
        upper(trim(market))                         as market,
        upper(trim(side))                           as side,
        quantity,
        price,
        upper(trim(currency))                       as currency,
        brokerage
    from {{ source('raw', 'trades') }}

),

fx as (

    select date, usd_per_aud from {{ source('raw', 'fx_rates') }}

),

with_fx as (

    select
        t.*,
        -- AUD trades need no conversion; USD trades take the latest rate on or before trade_date
        case when t.currency = 'AUD' then 1.0 else fx.usd_per_aud end as usd_per_aud
    from trades t
    asof left join fx
        on t.trade_date >= fx.date

)

select
    trade_id,
    trade_date,
    ticker,
    market,
    side,
    quantity,
    case when side = 'BUY' then quantity else -quantity end           as signed_quantity,
    price,
    currency,
    quantity * price                                                   as gross_value,
    brokerage,
    -- cash effect in trade currency: buys spend value + fee, sells receive value - fee
    case when side = 'BUY' then -(quantity * price + brokerage)
         else quantity * price - brokerage end                         as net_cash_flow,
    usd_per_aud,
    cast(quantity * price / usd_per_aud as decimal(18,2))             as gross_value_aud,
    cast(brokerage / usd_per_aud as decimal(18,2))                    as brokerage_aud,
    -- DECIMAL, not DOUBLE: money must reconcile to the cent
    cast(case when side = 'BUY' then -(quantity * price + brokerage)
              else quantity * price - brokerage end / usd_per_aud as decimal(18,2)) as net_cash_flow_aud
from with_fx
