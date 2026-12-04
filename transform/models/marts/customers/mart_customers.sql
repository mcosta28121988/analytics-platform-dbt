-- One row per customer: a person with at least one sales order (metrics.md).
-- dim_customers counts every order a person placed; this mart counts only
-- purchases, so a person whose only order was canceled is not a customer.
-- A purchase is a checkout: orders placed in the same second are one (D3).

with sales_orders as (

    select
        customer_unique_id,
        customer_state,
        order_id,
        purchased_at,
        item_count,
        gross_merchandise_value
    from {{ ref('fct_orders') }}
    where is_sales_order

),

first_orders as (

    -- state on the first sales order: where the customer was acquired
    select
        customer_unique_id,
        customer_state as first_purchase_state
    from sales_orders
    qualify row_number() over (
        partition by customer_unique_id
        order by purchased_at, order_id
    ) = 1

),

customer_totals as (

    select
        customer_unique_id,
        count(*) as order_count,
        count(distinct purchased_at) as purchase_count,
        sum(item_count) as item_count,
        sum(gross_merchandise_value) as gross_merchandise_value,
        min(purchased_at)::date as first_purchase_date,
        max(purchased_at)::date as last_purchase_date
    from sales_orders
    group by 1

),

final as (

    select
        -- ids
        customer_totals.customer_unique_id,

        -- strings
        first_orders.first_purchase_state,

        -- numerics: lifetime, sales orders only (additive across customers)
        customer_totals.order_count,
        customer_totals.purchase_count,
        customer_totals.item_count,
        customer_totals.gross_merchandise_value,

        -- booleans: came back for a new checkout
        customer_totals.purchase_count > 1 as is_repeat_buyer,

        -- dates: cohort = month of the first sales order
        customer_totals.first_purchase_date,
        customer_totals.last_purchase_date,
        date_trunc(
            'month', customer_totals.first_purchase_date
        ) as cohort_month

    from customer_totals
    inner join first_orders
        on customer_totals.customer_unique_id = first_orders.customer_unique_id

)

select * from final
