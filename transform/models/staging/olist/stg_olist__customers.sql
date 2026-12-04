-- One row per customer_id, which is a per-order key, not a person (D3).
-- customer_unique_id identifies the person.

with source as (

    select * from {{ source('olist', 'customers') }}

),

renamed as (

    select
        -- ids
        customer_id,
        customer_unique_id,

        -- strings: zip prefix stays text to keep leading zeros (D4)
        customer_zip_code_prefix,
        customer_city,
        customer_state,

        -- load metadata
        _source_file,
        _load_id,
        _load_date,
        _loaded_at

    from source

),

deduplicated as (

    {{ latest_version('renamed', 'customer_id') }}

)

select * from deduplicated
