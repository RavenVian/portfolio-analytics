-- One row per trading day: the RBA rate, quoted as US dollars per 1 Australian dollar.
-- Convert with AUD = USD / usd_per_aud. Keeping the RBA's own quote direction (rather than
-- flipping it to AUD per USD) means the numbers can be checked straight against the RBA's tables.

select
    date                                                as rate_date,
    usd_per_aud
from {{ source('raw', 'fx_rates') }}
where usd_per_aud is not null
qualify row_number() over (partition by date order by usd_per_aud) = 1
