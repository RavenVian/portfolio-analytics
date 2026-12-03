-- One row per sale matched to a lot: the capital gain or loss in AUD, and whether the 50% CGT
-- discount applies.
--
-- CGT discount: an individual who holds an asset for at least 12 months can halve the gain.
-- The ATO doesn't count the day you bought or the day you sold, so the sale must be AFTER the
-- 12-month anniversary: bought 1 Jan 2024 -> sold 1 Jan 2025 is NOT eligible, 2 Jan 2025 is.
--
-- We report GROSS gains per row plus the flag. The discount itself is applied per financial year,
-- after capital losses are netted off (ATO order: losses first, then the 50%). Not tax advice.

select
    match_id,
    sale_id,
    lot_id,
    ticker,
    acquired_date,
    sale_date,
    matched_quantity,
    cast(proceeds_aud as decimal(18,2))                             as proceeds_aud,
    cast(cost_base_aud as decimal(18,2))                            as cost_base_aud,
    cast(proceeds_aud - cost_base_aud as decimal(18,2))             as gain_aud,
    sale_date - acquired_date                                       as days_held,
    sale_date > acquired_date + interval 12 month                   as discount_eligible,
    -- Australian financial year (1 Jul - 30 Jun), named by the year it ends in.
    case when month(sale_date) >= 7 then year(sale_date) + 1
         else year(sale_date) end                                   as financial_year
from {{ ref('int_lot_matches') }}
