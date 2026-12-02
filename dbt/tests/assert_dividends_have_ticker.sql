-- Business rule: a dividend must name the ticker that paid it, and no other cash event should.
-- Without the ticker we can't attribute income to a holding (or, later, apply franking credits).
select *
from {{ ref('stg_cash_movements') }}
where (movement_type = 'DIVIDEND' and ticker is null)
   or (movement_type <> 'DIVIDEND' and ticker is not null)
