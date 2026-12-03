-- int_orders_enriched must have exactly one row per staging order, and its
-- money must equal the aggregates it joined (a fanout would inflate both).
-- Returns a row on mismatch.

with staging as (

    select count(*) as order_count
    from {{ ref('stg_olist__orders') }}

),

items as (

    select sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('int_order_items_aggregated_to_orders') }}

),

payments as (

    select sum(payment_total) as payment_total
    from {{ ref('int_order_payments_aggregated_to_orders') }}

),

enriched as (

    select
        count(*) as order_count,
        sum(gross_merchandise_value) as gross_merchandise_value,
        sum(payment_total) as payment_total
    from {{ ref('int_orders_enriched') }}

)

select
    staging.order_count as staging_orders,
    enriched.order_count as enriched_orders,
    items.gross_merchandise_value as items_gmv,
    enriched.gross_merchandise_value as enriched_gmv,
    payments.payment_total as payments_total,
    enriched.payment_total as enriched_payment_total
from staging
cross join items
cross join payments
cross join enriched
where
    staging.order_count != enriched.order_count
    or items.gross_merchandise_value != enriched.gross_merchandise_value
    or payments.payment_total != enriched.payment_total
