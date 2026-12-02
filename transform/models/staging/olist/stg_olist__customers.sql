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
        _loaded_at

    from source

),

deduplicated as (

    select *
    from renamed
    qualify row_number() over (
        partition by customer_id
        order by _loaded_at desc, _source_file desc
    ) = 1

)

select * from deduplicated
