-- Total value must equal holdings plus cash (allow 1 cent for rounding each part separately),
-- and drawdown can never be positive.
select p.calendar_date, p.total_value_aud, p.holdings_value_aud, p.cash_value_aud
from {{ ref('fct_portfolio_daily') }} p
where abs(p.total_value_aud - p.holdings_value_aud - p.cash_value_aud) > 0.01

union all

select r.calendar_date, null, null, r.drawdown
from {{ ref('fct_returns_daily') }} r
where r.drawdown > 1e-12
