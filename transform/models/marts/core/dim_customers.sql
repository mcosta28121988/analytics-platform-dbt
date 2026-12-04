-- One row per person (customer_unique_id, D3), with location and purchase
-- history. Location comes from the person's latest order, because people move
-- and the latest address is the best guess for where they are now. Counts use
-- every order whatever its status, the same rule as int_customer_orders, so a
-- repeat customer here is a repeat customer there.

with customer_orders as (

    select
        customer_unique_id,
        order_id,
        customer_zip_code_prefix,
        customer_city,
        customer_state,
        customer_purchase_number,
        purchased_at
    from {{ ref('int_customer_orders') }}

),

latest_location as (

    select
        customer_unique_id,
        customer_zip_code_prefix,
        customer_city,
        customer_state
    from customer_orders
    qualify row_number() over (
        partition by customer_unique_id
        order by purchased_at desc, order_id desc
    ) = 1

),

purchase_history as (

    select
        customer_unique_id,
        count(*) as lifetime_order_count,
        max(customer_purchase_number) as lifetime_purchase_count,
        count(
            distinct customer_zip_code_prefix
        ) as distinct_zip_code_prefix_count,
        min(purchased_at)::date as first_order_date,
        max(purchased_at)::date as last_order_date
    from customer_orders
    group by 1

),

final as (

    select
        -- ids
        latest_location.customer_unique_id,

        -- strings: location on the latest order; zip stays text (D4)
        latest_location.customer_zip_code_prefix,
        latest_location.customer_city,
        latest_location.customer_state,

        -- numerics
        purchase_history.lifetime_order_count,
        purchase_history.lifetime_purchase_count,
        purchase_history.distinct_zip_code_prefix_count,

        -- booleans: a repeat customer came back for a new checkout, not a
        -- split of the same one (same rule as is_repeat_order)
        purchase_history.lifetime_purchase_count > 1 as is_repeat_customer,

        -- dates
        purchase_history.first_order_date,
        purchase_history.last_order_date,
        date_trunc(
            'month', purchase_history.first_order_date
        ) as cohort_month

    from latest_location
    inner join purchase_history
        on
            latest_location.customer_unique_id
            = purchase_history.customer_unique_id

)

select * from final
