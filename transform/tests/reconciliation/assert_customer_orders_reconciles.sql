-- int_customer_orders must keep every order and every person, and each person
-- must have exactly one first order. Returns a row on mismatch.

with staging_orders as (

    select count(*) as order_count
    from {{ ref('stg_olist__orders') }}

),

staging_customers as (

    select count(distinct customer_unique_id) as person_count
    from {{ ref('stg_olist__customers') }}

),

customer_orders as (

    select
        count(*) as order_count,
        count(distinct customer_unique_id) as person_count,
        count_if(customer_order_number = 1) as first_order_count
    from {{ ref('int_customer_orders') }}

)

select
    staging_orders.order_count as staging_orders,
    customer_orders.order_count as customer_orders,
    staging_customers.person_count as staging_people,
    customer_orders.person_count as customer_order_people,
    customer_orders.first_order_count
from staging_orders
cross join staging_customers
cross join customer_orders
where
    staging_orders.order_count != customer_orders.order_count
    or staging_customers.person_count != customer_orders.person_count
    or customer_orders.first_order_count != customer_orders.person_count
