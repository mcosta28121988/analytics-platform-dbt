-- fct_orders must have exactly one row per staging order, and its GMV and
-- payment totals must equal the staging sums. Returns a row on mismatch.

with staging_orders as (

    select count(*) as order_count
    from {{ ref('stg_olist__orders') }}

),

staging_items as (

    select sum(price + freight_value) as gross_merchandise_value
    from {{ ref('stg_olist__order_items') }}

),

staging_payments as (

    select sum(payment_value) as payment_total
    from {{ ref('stg_olist__order_payments') }}

),

fact as (

    select
        count(*) as order_count,
        sum(gross_merchandise_value) as gross_merchandise_value,
        sum(payment_total) as payment_total
    from {{ ref('fct_orders') }}

)

select
    staging_orders.order_count as staging_orders,
    fact.order_count as fact_orders,
    staging_items.gross_merchandise_value as staging_gmv,
    fact.gross_merchandise_value as fact_gmv,
    staging_payments.payment_total as staging_payment_total,
    fact.payment_total as fact_payment_total
from staging_orders
cross join staging_items
cross join staging_payments
cross join fact
where
    staging_orders.order_count != fact.order_count
    or staging_items.gross_merchandise_value != fact.gross_merchandise_value
    or staging_payments.payment_total != fact.payment_total
