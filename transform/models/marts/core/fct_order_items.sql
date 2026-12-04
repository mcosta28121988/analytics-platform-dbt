-- One row per order item (112,650), for product and seller analysis.
-- Carries the order's status, purchase date and person, so Power BI can
-- filter items by date, status or customer straight from dim_date and
-- dim_customers, without joining this fact to fct_orders.

with order_items as (

    select
        order_item_id,
        order_id,
        product_id,
        seller_id,
        item_number,
        price,
        freight_value,
        shipping_limit_at
    from {{ ref('stg_olist__order_items') }}

),

customer_orders as (

    select
        order_id,
        customer_unique_id,
        order_status,
        is_repeat_order,
        purchase_date
    from {{ ref('int_customer_orders') }}

),

final as (

    select
        -- ids
        order_items.order_item_id,
        order_items.order_id,
        order_items.product_id,
        order_items.seller_id,
        customer_orders.customer_unique_id,

        -- strings
        customer_orders.order_status,

        -- numerics: money in BRL (additive); GMV per item, as in D7
        order_items.item_number,
        order_items.price,
        order_items.freight_value,
        order_items.price
        + order_items.freight_value as gross_merchandise_value,

        -- booleans
        customer_orders.is_repeat_order,

        -- dates: purchase_date links to dim_date
        customer_orders.purchase_date,

        -- timestamps
        order_items.shipping_limit_at

    from order_items
    inner join customer_orders
        on order_items.order_id = customer_orders.order_id

)

select * from final
