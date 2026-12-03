-- FIFO rule: for every sale, the units matched to lots add up to exactly the units sold.
-- Fewer means we sold units we never bought (missing buy); more would mean double-counting.
select t.trade_id, t.quantity as sold, coalesce(sum(m.matched_quantity), 0) as matched
from {{ ref('stg_trades') }} t
left join {{ ref('int_lot_matches') }} m
    on t.trade_id = m.sale_id
where t.side = 'SELL'
group by t.trade_id, t.quantity
having coalesce(sum(m.matched_quantity), 0) <> t.quantity
