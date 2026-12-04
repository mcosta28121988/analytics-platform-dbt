-- Every version of every order, typed: one row per order per raw batch that
-- delivered it. With the daily replay (ADR 0003) an order arrives again each
-- time its status or a lifecycle timestamp changes. stg_olist__orders keeps
-- the latest version; fct_order_status_history reads them all.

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
        _load_date,
        _loaded_at

    from source

)

select * from renamed
