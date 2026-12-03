-- Currency split identity: (1 + price return)(1 + currency return) = 1 + AUD return, within 1e-6.
-- If this fails, the price and FX legs were measured over different dates.
select *
from {{ ref('fct_return_attribution') }}
where abs((1 + local_price_return) * (1 + currency_return) - (1 + total_aud_return)) > 1e-6
