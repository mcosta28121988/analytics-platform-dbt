-- One row per order: its latest version (D3 and D8 logic comes later).
-- Typing lives in stg_olist__order_versions, so the current state and the
-- status history always read the same columns the same way.

with order_versions as (

    select
        order_id,
        customer_id,
        order_status,
        estimated_delivery_date,
        purchased_at,
        approved_at,
        delivered_to_carrier_at,
        delivered_to_customer_at,
        _source_file,
        _load_id,
        _load_date,
        _loaded_at
    from {{ ref('stg_olist__order_versions') }}

),

deduplicated as (

    {{ latest_version('order_versions', 'order_id') }}

)

select * from deduplicated
