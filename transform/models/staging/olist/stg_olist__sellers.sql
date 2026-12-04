-- One row per seller, with location.

with source as (

    select * from {{ source('olist', 'sellers') }}

),

renamed as (

    select
        -- ids
        seller_id,

        -- strings: zip prefix stays text to keep leading zeros (D4)
        seller_zip_code_prefix,
        seller_city,
        seller_state,

        -- load metadata
        _source_file,
        _load_id,
        _load_date,
        _loaded_at

    from source

),

deduplicated as (

    {{ latest_version('renamed', 'seller_id') }}

)

select * from deduplicated
