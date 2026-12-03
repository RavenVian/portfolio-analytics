-- One row per purchase, i.e. one tax parcel ("lot"), with its cost base and its place in the
-- FIFO queue of units bought for that ticker.
--
-- The FIFO trick: line up every unit ever bought for a ticker, in date order. A lot owns the
-- units from range_start to range_end on that line. Sales get the same treatment in
-- int_lot_matches, and a sale uses whichever lots its range overlaps.
--   buy 10, buy 5  ->  lot 1 = [0, 10), lot 2 = [10, 15)

select
    trade_id                                                        as lot_id,
    ticker,
    market,
    currency,
    trade_date                                                      as acquired_date,
    quantity,
    price,
    brokerage,
    -- Cost base = what you paid for the units + brokerage (ATO: incidental costs are included).
    quantity * price + brokerage                                    as cost_base,
    -- AUD at the RBA rate on the purchase date: the ATO wants each leg converted on its own date.
    cast((quantity * price + brokerage) / usd_per_aud as decimal(18,6)) as cost_base_aud,
    -- Running total of units bought for this ticker. Ties on the same date break by trade_id,
    -- so the order is always the same and the test results are repeatable.
    sum(quantity) over (
        partition by ticker
        order by trade_date, trade_id
        rows between unbounded preceding and current row
    ) - quantity                                                    as range_start,
    sum(quantity) over (
        partition by ticker
        order by trade_date, trade_id
        rows between unbounded preceding and current row
    )                                                               as range_end
from {{ ref('stg_trades') }}
where side = 'BUY'
