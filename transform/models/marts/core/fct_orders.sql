-- One row per order (99,441), whatever its status. Orders without items or
-- payment (D6) and orders with impossible dates (D8) are kept and flagged:
-- marts decide what to exclude, so totals here always reconcile to the source.
-- customer_unique_id links to dim_customers; customer_id is kept only to trace
-- an order back to the source.

with orders as (

    select * from {{ ref('int_orders_enriched') }}

),

customer_orders as (

    select
        order_id,
        customer_unique_id,
        customer_state,
        customer_order_number,
        customer_purchase_number,
        days_since_previous_order,
        is_repeat_order
    from {{ ref('int_customer_orders') }}

),

final as (

    select
        -- ids
        orders.order_id,
        customer_orders.customer_unique_id,
        orders.customer_id,

        -- strings
        orders.order_status,
        -- location on this order, not the person's latest (metrics.md)
        customer_orders.customer_state,
        orders.main_payment_type,
        orders.payment_reconciliation_status,

        -- numerics: items and money in BRL (additive)
        orders.item_count,
        orders.product_count,
        orders.seller_count,
        orders.items_subtotal,
        orders.freight_total,
        orders.gross_merchandise_value,
        orders.payment_line_count,
        orders.payment_total,
        orders.payment_gmv_difference,
        orders.max_installment_count,

        -- numerics: durations in days (non-additive, average only)
        orders.approval_days,
        orders.purchase_to_carrier_days,
        orders.carrier_to_customer_days,
        orders.delivery_days,
        orders.days_vs_estimate,

        -- numerics: satisfaction (non-additive)
        orders.review_score,
        orders.review_count,

        -- numerics: the person's purchase sequence
        customer_orders.customer_order_number,
        customer_orders.customer_purchase_number,
        customer_orders.days_since_previous_order,

        -- booleans: what the order has
        orders.has_items,
        orders.has_payment,
        orders.has_review,
        orders.has_voucher_payment,
        orders.has_review_comment,
        orders.has_mixed_review_scores,

        -- booleans: sales scope, the one definition every mart uses
        -- (metrics.md): has items and is not canceled or unavailable
        coalesce(
            orders.has_items
            and orders.order_status not in ({{ non_sales_order_statuses() }}),
            false
        ) as is_sales_order,

        -- booleans: customer
        customer_orders.is_repeat_order,

        -- booleans: delivery (is_late is null when delivery isn't measurable)
        orders.is_delivery_measurable,
        orders.is_late,

        -- booleans: D8 date-quality flags
        orders.has_date_issue,
        orders.has_missing_delivery_date,
        orders.has_delivery_date_on_undelivered_order,
        orders.is_carrier_before_purchase,
        orders.is_carrier_before_approval,
        orders.is_delivered_before_approval,
        orders.is_delivered_before_carrier,

        -- dates: purchase_date links to dim_date
        orders.purchase_date,
        orders.estimated_delivery_date,

        -- timestamps
        orders.purchased_at,
        orders.approved_at,
        orders.delivered_to_carrier_at,
        orders.delivered_to_customer_at

    from orders
    inner join customer_orders
        on orders.order_id = customer_orders.order_id

)

select * from final
