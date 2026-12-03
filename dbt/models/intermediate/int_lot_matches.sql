-- One row per (sale, lot) pair: how many units of that lot this sale used, under FIFO.
--
-- How it works (the interview story):
--   1. Give every sale a range on the same running count as the lots: sale_j = [S_(j-1), S_j).
--   2. Join each sale to every lot of the same ticker whose range OVERLAPS it.
--   3. Units matched = length of the overlap = min(ends) - max(starts).
--
-- Example: buy 10, buy 5, sell 12
--   lots:  [0, 10)  [10, 15)      sale: [0, 12)
--   lot 1 overlap = min(10,12) - max(0,0)  = 10
--   lot 2 overlap = min(15,12) - max(10,0) = 2
--
-- No loops, no cursors, no Python: two window functions and one join. That's why it scales to
-- millions of trades, where a row-by-row loop would not.

with sales as (

    select
        trade_id                                                    as sale_id,
        ticker,
        trade_date                                                  as sale_date,
        quantity                                                    as sale_quantity,
        price                                                       as sale_price,
        brokerage                                                   as sale_brokerage,
        usd_per_aud                                                 as sale_usd_per_aud,
        sum(quantity) over (
            partition by ticker
            order by trade_date, trade_id
            rows between unbounded preceding and current row
        ) - quantity                                                as range_start,
        sum(quantity) over (
            partition by ticker
            order by trade_date, trade_id
            rows between unbounded preceding and current row
        )                                                           as range_end
    from {{ ref('stg_trades') }}
    where side = 'SELL'

),

matched as (

    select
        s.sale_id,
        l.lot_id,
        s.ticker,
        l.acquired_date,
        s.sale_date,
        least(l.range_end, s.range_end) - greatest(l.range_start, s.range_start) as matched_quantity,
        l.quantity                                                  as lot_quantity,
        l.cost_base                                                 as lot_cost_base,
        l.cost_base_aud                                             as lot_cost_base_aud,
        s.sale_quantity,
        s.sale_price,
        s.sale_brokerage,
        s.sale_usd_per_aud
    from sales s
    join {{ ref('int_lots') }} l
        on  l.ticker = s.ticker
        -- two ranges overlap when each one starts before the other ends
        and l.range_start < s.range_end
        and s.range_start < l.range_end

)

select
    sale_id || '-' || lot_id                                        as match_id,
    sale_id,
    lot_id,
    ticker,
    acquired_date,
    sale_date,
    matched_quantity,
    -- The lot's cost base, shared out by the share of its units this sale used.
    cast(lot_cost_base     * matched_quantity / lot_quantity as decimal(18,6)) as cost_base,
    cast(lot_cost_base_aud * matched_quantity / lot_quantity as decimal(18,6)) as cost_base_aud,
    -- Proceeds = units x price - brokerage, with the sale's brokerage split across the lots it
    -- matched, in proportion to quantity (the brief's rule).
    cast(matched_quantity * sale_price
         - sale_brokerage * matched_quantity / sale_quantity as decimal(18,6))  as proceeds,
    cast((matched_quantity * sale_price
         - sale_brokerage * matched_quantity / sale_quantity)
         / sale_usd_per_aud as decimal(18,6))                                   as proceeds_aud
from matched
where matched_quantity > 0
