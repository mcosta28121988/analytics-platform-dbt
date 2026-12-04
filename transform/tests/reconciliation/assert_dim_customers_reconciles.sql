-- dim_customers must hold every person exactly once, its order counts must
-- add up to every order, and its repeat customers must match the people with
-- more than one checkout in int_customer_orders. Returns a row on mismatch.

with staging as (

    select count(distinct customer_unique_id) as person_count
    from {{ ref('stg_olist__customers') }}

),

customer_orders as (

    select
        count(*) as order_count,
        count(
            distinct iff(is_repeat_order, customer_unique_id, null)
        ) as repeat_person_count
    from {{ ref('int_customer_orders') }}

),

dimension as (

    select
        count(*) as person_count,
        sum(lifetime_order_count) as order_count,
        count_if(is_repeat_customer) as repeat_person_count
    from {{ ref('dim_customers') }}

)

select
    staging.person_count as staging_person_count,
    dimension.person_count as dimension_person_count,
    customer_orders.order_count as intermediate_order_count,
    dimension.order_count as dimension_order_count,
    customer_orders.repeat_person_count as intermediate_repeat_people,
    dimension.repeat_person_count as dimension_repeat_people
from staging
cross join customer_orders
cross join dimension
where
    staging.person_count != dimension.person_count
    or customer_orders.order_count != dimension.order_count
    or customer_orders.repeat_person_count != dimension.repeat_person_count
