-- Sales per day, customer state and product category (metrics.md), from the
-- items of sales orders. Holds GMV and item counts only: an order can have
-- items in several categories, so an order count here would overcount when
-- summed across categories. Order counts live in mart_sales.

with order_items as (

    select
        purchase_date,
        customer_state,
        product_id,
        price,
        freight_value,
        gross_merchandise_value
    from {{ ref('fct_order_items') }}
    where is_sales_order

),

products as (

    select
        product_id,
        product_category_name_english
    from {{ ref('dim_products') }}

),

daily_category_sales as (

    select
        -- dimensions: the grain
        order_items.purchase_date,
        order_items.customer_state,
        products.product_category_name_english,

        -- numerics: in BRL (additive)
        count(*) as item_count,
        sum(order_items.price) as price_total,
        sum(order_items.freight_value) as freight_total,
        sum(order_items.gross_merchandise_value) as gross_merchandise_value

    from order_items
    inner join products
        on order_items.product_id = products.product_id
    group by 1, 2, 3

)

select * from daily_category_sales
