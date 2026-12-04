-- One row per order (99,441), mapped to the person who placed it.
-- customer_id is created per order, so it cannot show repeat purchases;
-- customer_unique_id is the person (D3). Orders are numbered per person by
-- purchase time, with order_id breaking ties so the numbering is stable.
-- A repeat is a new purchase, not a new order: Olist sometimes splits one
-- checkout into several orders with the same purchase timestamp, so those
-- share a customer_purchase_number and do not count as repeats.
--
-- A table, not a view (docs/performance.md): it is read by three models and
-- 17 tests, and as a view each of those reads recomputed the window
-- functions over every order.

{{ config(materialized='table') }}

with orders as (

    select * from {{ ref('stg_olist__orders') }}

),

customers as (

    select * from {{ ref('stg_olist__customers') }}

),

orders_with_customers as (

    select
        orders.order_id,
        orders.customer_id,
        customers.customer_unique_id,
        customers.customer_zip_code_prefix,
        customers.customer_city,
        customers.customer_state,
        orders.order_status,
        orders.purchased_at
    from orders
    inner join customers
        on orders.customer_id = customers.customer_id

),

orders_numbered as (

    select
        *,
        row_number() over (
            partition by customer_unique_id
            order by purchased_at, order_id
        ) as customer_order_number,
        dense_rank() over (
            partition by customer_unique_id
            order by purchased_at
        ) as customer_purchase_number,
        lag(purchased_at) over (
            partition by customer_unique_id
            order by purchased_at, order_id
        ) as previous_purchased_at
    from orders_with_customers

),

customer_orders as (

    select
        -- ids
        order_id,
        customer_id,
        customer_unique_id,

        -- strings: location at the time of this order
        customer_zip_code_prefix,
        customer_city,
        customer_state,
        order_status,

        -- numerics
        customer_order_number,
        customer_purchase_number,
        round(
            datediff('second', previous_purchased_at, purchased_at) / 86400, 2
        ) as days_since_previous_order,

        -- booleans
        customer_purchase_number > 1 as is_repeat_order,

        -- dates
        purchased_at::date as purchase_date,

        -- timestamps
        purchased_at,
        previous_purchased_at

    from orders_numbered

)

select * from customer_orders
