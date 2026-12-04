-- One row per order (99,441): the order joined to its item, payment and review
-- aggregates, plus data-quality flags (D6, D8), delivery durations, lateness
-- (D9) and a payment-vs-GMV reconciliation status (D7).
-- Every order is kept. A duration is null when its two timestamps are in an
-- impossible order, so a flagged order drops out only of the KPI it breaks.
--
-- A table, not a view (docs/performance.md): it joins four models over RAW
-- and is read by fct_orders and 23 tests. As a view, each of those reads
-- recomputed the whole join.

{{ config(materialized='table') }}

with orders as (

    select * from {{ ref('stg_olist__orders') }}

),

order_items as (

    select * from {{ ref('int_order_items_aggregated_to_orders') }}

),

order_payments as (

    select * from {{ ref('int_order_payments_aggregated_to_orders') }}

),

order_reviews as (

    select * from {{ ref('int_order_reviews_aggregated_to_orders') }}

),

orders_joined as (

    -- Left joins: every aggregate is already one row per order, so the order
    -- count cannot change; orders without items, payments or reviews stay.
    select
        orders.order_id,
        orders.customer_id,
        orders.order_status,
        orders.estimated_delivery_date,
        orders.purchased_at,
        orders.approved_at,
        orders.delivered_to_carrier_at,
        orders.delivered_to_customer_at,
        order_items.item_count,
        order_items.product_count,
        order_items.seller_count,
        order_items.items_subtotal,
        order_items.freight_total,
        order_items.gross_merchandise_value,
        order_payments.main_payment_type,
        order_payments.payment_line_count,
        order_payments.payment_total,
        order_payments.max_installment_count,
        order_payments.has_voucher_payment,
        order_reviews.review_score,
        order_reviews.review_count,
        order_reviews.has_review_comment,
        order_reviews.has_mixed_review_scores,
        order_items.order_id is not null as has_items,
        order_payments.order_id is not null as has_payment,
        order_reviews.order_id is not null as has_review
    from orders
    left join order_items
        on orders.order_id = order_items.order_id
    left join order_payments
        on orders.order_id = order_payments.order_id
    left join order_reviews
        on orders.order_id = order_reviews.order_id

),

orders_flagged as (

    select
        *,

        -- D8 date-quality flags (coalesce: a missing date is not a conflict)
        coalesce(
            order_status = 'delivered' and delivered_to_customer_at is null,
            false
        ) as has_missing_delivery_date,
        coalesce(
            order_status != 'delivered'
            and delivered_to_customer_at is not null,
            false
        ) as has_delivery_date_on_undelivered_order,
        coalesce(
            delivered_to_carrier_at < purchased_at, false
        ) as is_carrier_before_purchase,
        coalesce(
            delivered_to_carrier_at < approved_at, false
        ) as is_carrier_before_approval,
        coalesce(
            delivered_to_customer_at < approved_at, false
        ) as is_delivered_before_approval,
        coalesce(
            delivered_to_customer_at < delivered_to_carrier_at, false
        ) as is_delivered_before_carrier,

        -- delivery can be measured: delivered, with a delivery date (D9)
        coalesce(
            order_status = 'delivered'
            and delivered_to_customer_at >= purchased_at,
            false
        ) as is_delivery_measurable,

        -- D7: positive = customer paid more than GMV
        payment_total - gross_merchandise_value as payment_gmv_difference

    from orders_joined

),

orders_enriched as (

    select
        -- ids
        order_id,
        customer_id,

        -- strings
        order_status,
        main_payment_type,
        case
            when not has_items then 'no_items'
            when not has_payment then 'no_payment'
            when payment_gmv_difference = 0 then 'matched'
            when
                abs(payment_gmv_difference)
                <= {{ var('payment_rounding_tolerance') }}
                then 'rounding'
            when
                payment_gmv_difference > 0 and max_installment_count > 1
                then 'instalment_interest'
            when payment_gmv_difference > 0 then 'overpaid_unexplained'
            else 'underpaid_unexplained'
        end as payment_reconciliation_status,

        -- numerics: items and money (BRL)
        item_count,
        product_count,
        seller_count,
        items_subtotal,
        freight_total,
        gross_merchandise_value,
        payment_line_count,
        payment_total,
        payment_gmv_difference,
        max_installment_count,

        -- numerics: durations in days (null when the order is impossible)
        round(
            datediff('second', purchased_at, approved_at) / 86400, 2
        ) as approval_days,
        case
            when not is_carrier_before_purchase
                then round(
                    datediff(
                        'second', purchased_at, delivered_to_carrier_at
                    ) / 86400,
                    2
                )
        end as purchase_to_carrier_days,
        case
            when is_delivery_measurable and not is_delivered_before_carrier
                then round(
                    datediff(
                        'second',
                        delivered_to_carrier_at,
                        delivered_to_customer_at
                    ) / 86400,
                    2
                )
        end as carrier_to_customer_days,
        case
            when is_delivery_measurable
                then round(
                    datediff(
                        'second', purchased_at, delivered_to_customer_at
                    ) / 86400,
                    2
                )
        end as delivery_days,
        case
            when is_delivery_measurable
                then datediff(
                    'day',
                    estimated_delivery_date,
                    delivered_to_customer_at::date
                )
        end as days_vs_estimate,

        -- numerics: satisfaction (non-additive)
        review_score,
        review_count,

        -- booleans: what the order has
        has_items,
        has_payment,
        has_review,
        has_voucher_payment,
        has_review_comment,
        has_mixed_review_scores,

        -- booleans: delivery (is_late is null when delivery isn't measurable)
        is_delivery_measurable,
        case
            when is_delivery_measurable
                then delivered_to_customer_at::date > estimated_delivery_date
        end as is_late,

        -- booleans: D8 date-quality flags
        has_missing_delivery_date,
        has_delivery_date_on_undelivered_order,
        is_carrier_before_purchase,
        is_carrier_before_approval,
        is_delivered_before_approval,
        is_delivered_before_carrier,
        (
            has_missing_delivery_date
            or has_delivery_date_on_undelivered_order
            or is_carrier_before_purchase
            or is_carrier_before_approval
            or is_delivered_before_approval
            or is_delivered_before_carrier
        ) as has_date_issue,

        -- dates
        purchased_at::date as purchase_date,
        estimated_delivery_date,

        -- timestamps
        purchased_at,
        approved_at,
        delivered_to_carrier_at,
        delivered_to_customer_at

    from orders_flagged

)

select * from orders_enriched
