-- One row per line on a month-end broker statement: either a POSITION (ticker + units held)
-- or a CASH line (currency + balance). This is the "answer key" the reconciliation tests check
-- our own positions and cash against.

select
    statement_date,
    upper(trim(line_type))                              as line_type,
    nullif(upper(trim(ticker)), '')                     as ticker,
    upper(trim(currency))                               as currency,
    quantity,
    cash_balance
from {{ source('raw', 'broker_statements') }}
