-- One row per currency per calendar day: the cash balance at the END of that day, in that currency.
--
-- Cash changes for two reasons, so we stack both into one list of cash flows and take a running total:
--   1. trades:          buys spend (price x qty + brokerage), sells receive (price x qty - brokerage)
--   2. cash movements:  deposits, withdrawals, dividends, fees, and both legs of each FX conversion
-- AUD and USD are kept apart: the broker statement shows one balance per currency, and that's what
-- we reconcile against. Converting USD cash to AUD happens later, in the portfolio-value mart.

with flows as (

    select trade_date as flow_date, currency, net_cash_flow as amount
    from {{ ref('stg_trades') }}

    union all

    select movement_date, currency, signed_amount
    from {{ ref('stg_cash_movements') }}

),

daily_flows as (

    select flow_date, currency, sum(amount) as net_flow
    from flows
    group by flow_date, currency

),

currencies as (

    select currency, min(flow_date) as first_flow_date
    from daily_flows
    group by currency

),

currency_days as (

    select c.calendar_date, cur.currency
    from {{ ref('int_calendar') }} c
    join currencies cur
        on c.calendar_date >= cur.first_flow_date

)

select
    cd.calendar_date,
    cd.currency,
    cast(coalesce(df.net_flow, 0) as decimal(18,2))     as net_flow,
    cast(sum(coalesce(df.net_flow, 0)) over (
        partition by cd.currency
        order by cd.calendar_date
        rows between unbounded preceding and current row
    ) as decimal(18,2))                                 as cash_balance
from currency_days cd
left join daily_flows df
    on cd.currency = df.currency
   and cd.calendar_date = df.flow_date
