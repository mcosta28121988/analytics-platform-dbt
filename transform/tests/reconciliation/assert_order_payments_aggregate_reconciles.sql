-- Aggregating payment lines to order grain must not lose or double anything:
-- same number of lines, orders and money as staging. Returns a row on mismatch.

with staging as (

    select
        count(*) as payment_line_count,
        count(distinct order_id) as order_count,
        sum(payment_value) as payment_total
    from {{ ref('stg_olist__order_payments') }}

),

aggregated as (

    select
        sum(payment_line_count) as payment_line_count,
        count(*) as order_count,
        sum(payment_total) as payment_total
    from {{ ref('int_order_payments_aggregated_to_orders') }}

)

select
    staging.*,
    aggregated.*
from staging
cross join aggregated
where
    staging.payment_line_count <> aggregated.payment_line_count
    or staging.order_count <> aggregated.order_count
    or staging.payment_total <> aggregated.payment_total
