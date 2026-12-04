-- Aggregating items to order grain must not lose or double anything:
-- same number of items, orders and money as staging. Returns a row on mismatch.

with staging as (

    select
        count(*) as item_count,
        count(distinct order_id) as order_count,
        sum(price) as items_subtotal,
        sum(freight_value) as freight_total
    from {{ ref('stg_olist__order_items') }}

),

aggregated as (

    select
        sum(item_count) as item_count,
        count(*) as order_count,
        sum(items_subtotal) as items_subtotal,
        sum(freight_total) as freight_total
    from {{ ref('int_order_items_aggregated_to_orders') }}

)

-- one column per side, so a failure can be stored as a table
select
    staging.item_count as staging_item_count,
    aggregated.item_count as aggregated_item_count,
    staging.order_count as staging_order_count,
    aggregated.order_count as aggregated_order_count,
    staging.items_subtotal as staging_items_subtotal,
    aggregated.items_subtotal as aggregated_items_subtotal,
    staging.freight_total as staging_freight_total,
    aggregated.freight_total as aggregated_freight_total
from staging
cross join aggregated
where
    staging.item_count <> aggregated.item_count
    or staging.order_count <> aggregated.order_count
    or staging.items_subtotal <> aggregated.items_subtotal
    or staging.freight_total <> aggregated.freight_total
