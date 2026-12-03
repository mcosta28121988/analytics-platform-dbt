-- One row per order that has items: item counts and money, summed to order
-- grain so it can be joined to orders without fanout (D2).
-- Gross merchandise value (GMV) = price + freight, the revenue definition (D7).

with order_items as (

    select
        order_id,
        product_id,
        seller_id,
        price,
        freight_value,
        shipping_limit_at
    from {{ ref('stg_olist__order_items') }}

),

aggregated_to_orders as (

    select
        -- ids
        order_id,

        -- numerics
        count(*) as item_count,
        count(distinct product_id) as product_count,
        count(distinct seller_id) as seller_count,
        sum(price) as items_subtotal,
        sum(freight_value) as freight_total,
        sum(price + freight_value) as gross_merchandise_value,

        -- timestamps: the latest deadline across the order's sellers
        max(shipping_limit_at) as last_shipping_limit_at

    from order_items
    group by 1

)

select * from aggregated_to_orders
