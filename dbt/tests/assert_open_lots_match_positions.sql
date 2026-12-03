-- Cross-check two independent routes to the same number: units left in open lots (FIFO route)
-- must equal the latest holding in int_positions_daily (running-total route).
with lots as (
    select ticker, sum(open_quantity) as qty from {{ ref('fct_unrealised_gains') }} group by ticker
),
positions as (
    select ticker, quantity_held as qty
    from {{ ref('int_positions_daily') }}
    where calendar_date = (select max(calendar_date) from {{ ref('int_positions_daily') }})
      and quantity_held <> 0
)
select coalesce(l.ticker, p.ticker) as ticker, l.qty as lots_qty, p.qty as positions_qty
from lots l
full outer join positions p on l.ticker = p.ticker
where l.qty is distinct from p.qty
