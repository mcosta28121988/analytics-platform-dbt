-- Delivery performance per purchase day and customer state (metrics.md, D9),
-- from sales orders. Durations are stored as totals with their own counts:
-- a duration is null when the order's dates are impossible (D8), so each
-- average has the denominator of the orders that have that duration.

with orders as (

    select
        purchase_date,
        customer_state,
        is_delivery_measurable,
        is_late,
        delivery_days,
        days_vs_estimate,
        approval_days
    from {{ ref('fct_orders') }}
    where is_sales_order

),

daily_delivery as (

    select
        -- dimensions: the grain, joins to dim_date
        purchase_date,
        customer_state,

        -- numerics: counts (additive)
        count(*) as order_count,
        count_if(is_delivery_measurable) as measurable_order_count,
        count_if(is_late) as late_order_count,
        count(approval_days) as approved_order_count,

        -- numerics: duration totals in days (divide by their count)
        coalesce(sum(delivery_days), 0) as delivery_days_total,
        coalesce(sum(days_vs_estimate), 0) as days_vs_estimate_total,
        coalesce(sum(approval_days), 0) as approval_days_total

    from orders
    group by 1, 2

)

select * from daily_delivery
