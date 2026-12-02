-- One row per order. Thin cleanup of raw orders: rename, cast, deduplicate.
-- No business logic here: validity flags (D8) and lateness (D9) come later.

with source as (

    select * from {{ source('olist', 'orders') }}

),

renamed as (

    select
        -- ids
        order_id,
        customer_id,

        -- strings
        order_status,

        -- dates: the estimate is always midnight in raw, so it is a date
        to_date(
            order_estimated_delivery_date, 'YYYY-MM-DD HH24:MI:SS'
        ) as estimated_delivery_date,

        -- timestamps (Brazil local time as delivered, no time zone)
        to_timestamp_ntz(
            order_purchase_timestamp, 'YYYY-MM-DD HH24:MI:SS'
        ) as purchased_at,
        to_timestamp_ntz(
            order_approved_at, 'YYYY-MM-DD HH24:MI:SS'
        ) as approved_at,
        to_timestamp_ntz(
            order_delivered_carrier_date, 'YYYY-MM-DD HH24:MI:SS'
        ) as delivered_to_carrier_at,
        to_timestamp_ntz(
            order_delivered_customer_date, 'YYYY-MM-DD HH24:MI:SS'
        ) as delivered_to_customer_at,

        -- load metadata (lineage back to the raw file)
        _source_file,
        _load_id,
        _loaded_at

    from source

),

deduplicated as (

    -- Raw is append-only: from Phase 8 the same order can arrive in several
    -- files. Keep the most recently loaded version of each order.
    select *
    from renamed
    qualify row_number() over (
        partition by order_id
        order by _loaded_at desc, _source_file desc
    ) = 1

)

select * from deduplicated
