-- fct_order_items must have exactly one row per staging item, its price and
-- freight must equal staging to the cent, and its GMV must equal fct_orders
-- GMV, so the two facts never disagree. Returns a row on mismatch.

with staging as (

    select
        count(*) as item_count,
        sum(price) as price_total,
        sum(freight_value) as freight_total
    from {{ ref('stg_olist__order_items') }}

),

orders as (

    select sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('fct_orders') }}

),

fact as (

    select
        count(*) as item_count,
        sum(price) as price_total,
        sum(freight_value) as freight_total,
        sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('fct_order_items') }}

)

select
    staging.item_count as staging_items,
    fact.item_count as fact_items,
    staging.price_total as staging_price,
    fact.price_total as fact_price,
    staging.freight_total as staging_freight,
    fact.freight_total as fact_freight,
    orders.gross_merchandise_value as orders_gmv,
    fact.gross_merchandise_value as items_gmv
from staging
cross join orders
cross join fact
where
    staging.item_count != fact.item_count
    or staging.price_total != fact.price_total
    or staging.freight_total != fact.freight_total
    or orders.gross_merchandise_value != fact.gross_merchandise_value
