-- One row per cash event, with the amount signed (money in = positive) in its own currency AND in AUD.
-- `is_external_flow` marks the only events that count as money entering or leaving the portfolio
-- (deposits and withdrawals). TWR strips these out; dividends, fees and FX conversions stay inside.

with movements as (

    select
        movement_id,
        date                                            as movement_date,
        upper(trim(type))                               as movement_type,
        upper(trim(currency))                           as currency,
        nullif(upper(trim(ticker)), '')                 as ticker,
        amount
    from {{ source('raw', 'cash_movements') }}

),

signed as (

    -- Enforce the sign from the event type, so a broker export that writes withdrawals and fees as
    -- positive numbers still lands the right way round. FX_CONVERSION keeps its own sign: each
    -- conversion is two rows, AUD out (negative) and USD in (positive).
    select
        *,
        case
            when movement_type in ('DEPOSIT', 'DIVIDEND')  then  abs(amount)
            when movement_type in ('WITHDRAWAL', 'FEE')    then -abs(amount)
            else amount
        end                                             as signed_amount
    from movements

),

fx as (

    select date, usd_per_aud from {{ source('raw', 'fx_rates') }}

),

with_fx as (

    -- Same ASOF join as stg_trades: the latest RBA rate on or before the event date.
    select
        s.*,
        case when s.currency = 'AUD' then 1.0 else fx.usd_per_aud end as usd_per_aud
    from signed s
    asof left join fx
        on s.movement_date >= fx.date

)

select
    movement_id,
    movement_date,
    movement_type,
    currency,
    ticker,
    signed_amount,
    usd_per_aud,
    cast(signed_amount / usd_per_aud as decimal(18,2))             as signed_amount_aud,
    movement_type in ('DEPOSIT', 'WITHDRAWAL')                      as is_external_flow
from with_fx
