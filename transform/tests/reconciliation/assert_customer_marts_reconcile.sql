-- mart_customers must equal fct_orders: every person with a sales order is a
-- customer exactly once, and their orders and GMV add up. Returns a row on
-- mismatch.

with fact as (

    select
        count(distinct customer_unique_id) as customer_count,
        count(*) as order_count,
        sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('fct_orders') }}
    where is_sales_order

),

customers as (

    select
        count(*) as customer_count,
        sum(order_count) as order_count,
        sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('mart_customers') }}

)

select
    fact.customer_count as fact_customers,
    customers.customer_count as mart_customers,
    fact.order_count as fact_orders,
    customers.order_count as mart_orders,
    fact.gross_merchandise_value as fact_gmv,
    customers.gross_merchandise_value as mart_gmv
from fact
cross join customers
where
    fact.customer_count != customers.customer_count
    or fact.order_count != customers.order_count
    or fact.gross_merchandise_value != customers.gross_merchandise_value
