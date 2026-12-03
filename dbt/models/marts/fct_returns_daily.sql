-- One row per calendar day: the portfolio's time-weighted return (TWR), IVV's return over the
-- same dates as a benchmark, and the drawdown.
--
-- Time-weighted return answers "how well did the INVESTMENTS do?", ignoring when you happened
-- to add money. A $1,500 deposit isn't a 10% gain, so each day's return strips the flow out.
-- Deposits are treated as arriving at the START of the day:
--
--     r_d = V_d / (V_(d-1) + F_d) - 1          cumulative TWR = product of (1 + r_d) - 1
--
-- Returns use DOUBLE, not DECIMAL: they're ratios that get multiplied hundreds of times, not
-- money that has to reconcile to the cent.

with daily as (

    select
        calendar_date,
        cast(total_value_aud as double)                             as value_aud,
        cast(external_flow_aud as double)                           as flow_aud,
        coalesce(lag(cast(total_value_aud as double)) over (order by calendar_date), 0) as prev_value_aud
    from {{ ref('fct_portfolio_daily') }}

),

daily_returns as (

    select
        *,
        case when prev_value_aud + flow_aud = 0 then 0
             else value_aud / (prev_value_aud + flow_aud) - 1 end    as daily_return
    from daily

),

cumulative as (

    select
        *,
        -- product of (1 + r) over all days so far, done as exp(sum(ln)) because SQL has no
        -- running-product window function
        exp(sum(ln(1 + daily_return)) over (order by calendar_date
            rows between unbounded preceding and current row)) - 1   as cumulative_twr
    from daily_returns

),

ivv as (

    -- Benchmark: IVV's price return in AUD from the portfolio's first day. These closes exclude
    -- distributions, so this is a PRICE return (it understates IVV's total return slightly).
    select
        calendar_date,
        cast(close_aud as double)
            / first_value(cast(close_aud as double)) over (order by calendar_date) - 1
                                                                    as ivv_cumulative_return
    from {{ ref('int_prices_daily') }}
    where ticker = 'IVV'

)

select
    c.calendar_date,
    c.value_aud,
    c.flow_aud,
    c.daily_return,
    c.cumulative_twr,
    i.ivv_cumulative_return,
    -- drawdown: how far the growth index sits below its highest point so far
    (1 + c.cumulative_twr)
        / max(1 + c.cumulative_twr) over (order by c.calendar_date
              rows between unbounded preceding and current row) - 1 as drawdown
from cumulative c
left join ivv i
    on c.calendar_date = i.calendar_date
