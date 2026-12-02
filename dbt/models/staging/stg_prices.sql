-- One row per ticker per trading day: typed, cleaned and deduplicated.
-- Price feeds sometimes repeat a day (re-downloads, corrections). If they do, keep one row
-- deterministically, so every join downstream stays one-to-one.

select
    date                                                as price_date,
    upper(trim(ticker))                                 as ticker,
    upper(trim(currency))                               as currency,
    close
from {{ source('raw', 'prices') }}
where close is not null
qualify row_number() over (
    partition by upper(trim(ticker)), date
    order by close desc          -- arbitrary but deterministic tie-break
) = 1
