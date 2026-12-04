-- Sales per day and customer state (metrics.md). Every order is read, so the
-- mart can count orders placed and canceled as well as sales; money and item
-- counts come from sales orders only (is_sales_order). Stores sums and counts
-- only: Power BI computes AOV, items per order and rates as ratios of sums.

with orders as (

    select
        purchase_date,
        customer_state,
        order_status,
        is_sales_order,
        item_count,
        items_subtotal,
        freight_total,
        gross_merchandise_value
    from {{ ref('fct_orders') }}

),

daily_sales as (

    select
        -- dimensions: the grain, joins to dim_date
        purchase_date,
        customer_state,

        -- numerics: order counts
        count(*) as placed_order_count,
        count_if(is_sales_order) as order_count,
        count_if(
            order_status in ({{ non_sales_order_statuses() }})
        ) as canceled_order_count,

        -- numerics: sales orders only, in BRL (additive)
        coalesce(sum(iff(is_sales_order, item_count, 0)), 0) as item_count,
        coalesce(
            sum(iff(is_sales_order, items_subtotal, 0)), 0
        ) as items_subtotal,
        coalesce(
            sum(iff(is_sales_order, freight_total, 0)), 0
        ) as freight_total,
        coalesce(
            sum(iff(is_sales_order, gross_merchandise_value, 0)), 0
        ) as gross_merchandise_value

    from orders
    group by 1, 2

)

select * from daily_sales
