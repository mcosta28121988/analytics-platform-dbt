-- One row per order that has payments. An order can be paid in several lines
-- and with several methods (mostly credit card + voucher), so the lines are
-- summed to order grain before any join to orders (D2).

with payments as (

    select
        order_id,
        payment_type,
        installment_count,
        payment_value
    from {{ ref('stg_olist__order_payments') }}

),

payment_type_totals as (

    select
        order_id,
        payment_type,
        sum(payment_value) as payment_type_total
    from payments
    group by 1, 2

),

main_payment_types as (

    -- The method that paid the most. Ties are broken alphabetically so the
    -- result is deterministic (no ties exist in the current data).
    select
        order_id,
        payment_type as main_payment_type
    from payment_type_totals
    qualify row_number() over (
        partition by order_id
        order by payment_type_total desc, payment_type asc
    ) = 1

),

order_totals as (

    select
        order_id,
        count(*) as payment_line_count,
        count(distinct payment_type) as payment_type_count,
        sum(payment_value) as payment_total,
        max(installment_count) as max_installment_count,
        boolor_agg(payment_type = 'voucher') as has_voucher_payment
    from payments
    group by 1

),

aggregated_to_orders as (

    select
        -- ids
        order_totals.order_id,

        -- strings
        main_payment_types.main_payment_type,

        -- numerics
        order_totals.payment_line_count,
        order_totals.payment_type_count,
        order_totals.payment_total,
        order_totals.max_installment_count,

        -- booleans
        order_totals.has_voucher_payment

    from order_totals
    inner join main_payment_types
        on order_totals.order_id = main_payment_types.order_id

)

select * from aggregated_to_orders
