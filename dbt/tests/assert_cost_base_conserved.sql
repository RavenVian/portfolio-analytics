-- Conservation check: for each ticker, cost base that has been sold (realised) plus cost base
-- still held (unrealised) equals the total cost base ever bought. Nothing created, nothing lost.
-- Tolerance: rows are rounded to the cent, so allow 1 cent of rounding per lot.
with bought as (
    select ticker, sum(cost_base_aud) as total, count(*) as n_lots
    from {{ ref('int_lots') }} group by ticker
),
realised as (
    select ticker, sum(cost_base_aud) as total from {{ ref('fct_realised_gains') }} group by ticker
),
open as (
    select ticker, sum(cost_base_aud) as total from {{ ref('fct_unrealised_gains') }} group by ticker
)
select b.ticker, b.total as bought, r.total as realised, o.total as still_held
from bought b
left join realised r on b.ticker = r.ticker
left join open o on b.ticker = o.ticker
where abs(b.total - coalesce(r.total, 0) - coalesce(o.total, 0)) > 0.01 * b.n_lots
