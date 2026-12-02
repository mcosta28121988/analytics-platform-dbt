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
        _loaded_at

    from source

),

deduplicated as (

    select *
    from renamed
    qualify row_number() over (
        partition by seller_id
        order by _loaded_at desc, _source_file desc
    ) = 1

)

select * from deduplicated
