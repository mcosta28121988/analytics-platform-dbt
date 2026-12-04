-- mart_sales must equal fct_orders: every order placed, and the GMV and items
-- of sales orders. mart_sales_by_category must carry the same GMV and items,
-- so the two sales marts never disagree. Returns a row on mismatch.

with fact as (

    select
        count(*) as placed_order_count,
        count_if(is_sales_order) as order_count,
        sum(iff(is_sales_order, item_count, 0)) as item_count,
        sum(iff(is_sales_order, gross_merchandise_value, 0))
            as gross_merchandise_value
    from {{ ref('fct_orders') }}

),

sales as (

    select
        sum(placed_order_count) as placed_order_count,
        sum(order_count) as order_count,
        sum(item_count) as item_count,
        sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('mart_sales') }}

),

by_category as (

    select
        sum(item_count) as item_count,
        sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('mart_sales_by_category') }}

)

select
    fact.placed_order_count as fact_placed_orders,
    sales.placed_order_count as mart_placed_orders,
    fact.order_count as fact_sales_orders,
    sales.order_count as mart_sales_orders,
    fact.item_count as fact_items,
    sales.item_count as mart_items,
    by_category.item_count as category_items,
    fact.gross_merchandise_value as fact_gmv,
    sales.gross_merchandise_value as mart_gmv,
    by_category.gross_merchandise_value as category_gmv
from fact
cross join sales
cross join by_category
where
    fact.placed_order_count != sales.placed_order_count
    or fact.order_count != sales.order_count
    or fact.item_count != sales.item_count
    or fact.item_count != by_category.item_count
    or fact.gross_merchandise_value != sales.gross_merchandise_value
    or fact.gross_merchandise_value != by_category.gross_merchandise_value
