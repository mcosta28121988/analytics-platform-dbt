-- Seller performance per purchase month (metrics.md), from the seller's own
-- items on sales orders. Items are first rolled up to one row per seller and
-- order, so an order with 3 items from one seller counts once in the order,
-- late and review counts. An order's lateness and review count for every
-- seller in it. Only months in which the seller sold appear.

with sales_items as (

    select
        order_id,
        seller_id,
        purchase_date,
        price,
        freight_value,
        gross_merchandise_value
    from {{ ref('fct_order_items') }}
    where is_sales_order

),

orders as (

    select
        order_id,
        is_delivery_measurable,
        is_late,
        review_score
    from {{ ref('fct_orders') }}

),

sellers as (

    select
        seller_id,
        seller_state
    from {{ ref('dim_sellers') }}

),

seller_orders as (

    select
        sales_items.seller_id,
        sales_items.order_id,
        date_trunc('month', sales_items.purchase_date) as purchase_month,
        count(*) as item_count,
        sum(sales_items.price) as price_total,
        sum(sales_items.freight_value) as freight_total,
        sum(sales_items.gross_merchandise_value) as gross_merchandise_value
    from sales_items
    group by 1, 2, 3

),

seller_months as (

    select
        seller_orders.seller_id,
        seller_orders.purchase_month,
        count(*) as order_count,
        sum(seller_orders.item_count) as item_count,
        sum(seller_orders.price_total) as price_total,
        sum(seller_orders.freight_total) as freight_total,
        sum(seller_orders.gross_merchandise_value) as gross_merchandise_value,
        count_if(orders.is_delivery_measurable) as measurable_order_count,
        count_if(orders.is_late) as late_order_count,
        count(orders.review_score) as reviewed_order_count,
        coalesce(sum(orders.review_score), 0) as review_score_total
    from seller_orders
    inner join orders
        on seller_orders.order_id = orders.order_id
    group by 1, 2

),

final as (

    select
        -- ids
        seller_months.seller_id,

        -- strings
        sellers.seller_state,

        -- dates: the month of purchase, joins to dim_date (first of month)
        seller_months.purchase_month,

        -- numerics: the seller's own items, BRL (additive across sellers)
        seller_months.item_count,
        seller_months.price_total,
        seller_months.freight_total,
        seller_months.gross_merchandise_value,

        -- numerics: per order (non-additive across sellers)
        seller_months.order_count,
        seller_months.measurable_order_count,
        seller_months.late_order_count,
        seller_months.reviewed_order_count,
        seller_months.review_score_total

    from seller_months
    inner join sellers
        on seller_months.seller_id = sellers.seller_id

)

select * from final
