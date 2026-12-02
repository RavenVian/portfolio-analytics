-- Business rule: a forward-filled price is never more than 5 days old.
-- A longer gap means the price feed is missing data (delisting, bad download), and the holding
-- would be valued at a stale price without anyone noticing. 5 days covers a long weekend
-- plus a public holiday.
select *
from {{ ref('int_prices_daily') }}
where price_age_days > 5
