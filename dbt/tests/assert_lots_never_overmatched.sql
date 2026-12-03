-- FIFO rule: no lot can have more units sold out of it than were bought in it.
select l.lot_id, l.quantity as bought, sum(m.matched_quantity) as matched
from {{ ref('int_lots') }} l
join {{ ref('int_lot_matches') }} m
    on l.lot_id = m.lot_id
group by l.lot_id, l.quantity
having sum(m.matched_quantity) > l.quantity
