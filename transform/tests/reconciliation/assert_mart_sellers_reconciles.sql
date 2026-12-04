-- mart_sellers must carry exactly the items and GMV of sales orders in
-- fct_order_items, and its order counts must equal the distinct seller and
-- order pairs, so no order is counted twice for the same seller. Late orders
-- can never exceed measurable ones. Returns a row on mismatch.

with fact as (

    select
        count(*) as item_count,
        sum(gross_merchandise_value) as gross_merchandise_value,
        count(distinct seller_id, order_id) as seller_order_count
    from {{ ref('fct_order_items') }}
    where is_sales_order

),

mart as (

    select
        sum(item_count) as item_count,
        sum(gross_merchandise_value) as gross_merchandise_value,
        sum(order_count) as seller_order_count,
        count_if(late_order_count > measurable_order_count)
            as impossible_rows
    from {{ ref('mart_sellers') }}

)

select
    fact.item_count as fact_items,
    mart.item_count as mart_items,
    fact.gross_merchandise_value as fact_gmv,
    mart.gross_merchandise_value as mart_gmv,
    fact.seller_order_count as fact_seller_orders,
    mart.seller_order_count as mart_seller_orders,
    mart.impossible_rows
from fact
cross join mart
where
    fact.item_count != mart.item_count
    or fact.gross_merchandise_value != mart.gross_merchandise_value
    or fact.seller_order_count != mart.seller_order_count
    or mart.impossible_rows > 0
