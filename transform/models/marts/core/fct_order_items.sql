-- One row per order item, for product and seller analysis. Carries the
-- order's status, purchase date and person, so Power BI can filter items by
-- date, status or customer straight from dim_date and dim_customers, without
-- joining this fact to fct_orders.
--
-- Incremental (ADR 0003): items never change, but their order's status does,
-- and the status decides is_sales_order. So each run reprocesses the items of
-- every order that received a new version since the last run, with a
-- lookback window for late or re-run loads. A new item always arrives in the
-- same batch as its order's first version, so it is picked up the same way.

{{
    config(
        materialized='incremental',
        unique_key='order_item_id',
        incremental_strategy='merge',
        on_schema_change='fail'
    )
}}

with
{% if is_incremental() %}
    watermark as (

        -- the latest order load already in this table, minus the lookback
        select
            dateadd(
                'day',
                -{{ var('incremental_lookback_days') }},
                max(_order_loaded_at)
            ) as loaded_since
        from {{ this }}

    ),
{% endif %}

orders as (

    -- latest version of each order and when it was loaded; on an incremental
    -- run, only orders with a version newer than the watermark
    select
        latest_orders.order_id,
        latest_orders._loaded_at
    from {{ ref('stg_olist__orders') }} as latest_orders
    {% if is_incremental() %}
        inner join watermark
            on latest_orders._loaded_at > watermark.loaded_since
    {% endif %}

),

order_items as (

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
        customer_state,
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
        -- location on this order, not the person's latest (metrics.md)
        customer_orders.customer_state,

        -- numerics: money in BRL (additive); GMV per item, as in D7
        order_items.item_number,
        order_items.price,
        order_items.freight_value,
        order_items.price
        + order_items.freight_value as gross_merchandise_value,

        -- booleans: an item has an order, so only the status decides
        -- whether it is a sale (same rule as fct_orders.is_sales_order)
        customer_orders.order_status not in ({{ non_sales_order_statuses() }})
            as is_sales_order,
        customer_orders.is_repeat_order,

        -- dates: purchase_date links to dim_date
        customer_orders.purchase_date,

        -- timestamps
        order_items.shipping_limit_at,

        -- pipeline metadata: when the order's latest version was loaded, the
        -- watermark for the next incremental run
        orders._loaded_at as _order_loaded_at

    from orders
    inner join order_items
        on orders.order_id = order_items.order_id
    inner join customer_orders
        on orders.order_id = customer_orders.order_id

)

select * from final
