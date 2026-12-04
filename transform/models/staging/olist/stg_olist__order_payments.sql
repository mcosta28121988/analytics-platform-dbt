-- One row per payment line. An order can be paid in several lines (vouchers,
-- split cards). Payment value is a separate measure, not revenue (D7).

with source as (

    select * from {{ source('olist', 'order_payments') }}

),

renamed as (

    select
        -- ids
        order_id || '-' || payment_sequential as order_payment_id,
        order_id,

        -- strings
        payment_type,

        -- numerics
        to_number(payment_sequential) as payment_number,
        to_number(payment_installments) as installment_count,
        to_number(payment_value, 10, 2) as payment_value,

        -- load metadata
        _source_file,
        _load_id,
        _load_date,
        _loaded_at

    from source

),

deduplicated as (

    {{ latest_version('renamed', 'order_payment_id') }}

)

select * from deduplicated
