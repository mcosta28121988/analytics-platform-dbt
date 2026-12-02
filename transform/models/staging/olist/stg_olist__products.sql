-- One row per product. Fixes the source typos *_lenght -> *_length (D12).
-- A missing category stays null here; dim_products maps it to 'unknown' (D5).

with source as (

    select * from {{ source('olist', 'products') }}

),

renamed as (

    select
        -- ids
        product_id,

        -- strings: Portuguese category name, the key to the translation table
        product_category_name,

        -- numerics: listing quality (characters, photo count)
        to_number(product_name_lenght) as product_name_length,
        to_number(product_description_lenght) as product_description_length,
        to_number(product_photos_qty) as product_photo_count,

        -- numerics: package size, units in the name
        to_number(product_weight_g) as product_weight_g,
        to_number(product_length_cm) as product_length_cm,
        to_number(product_height_cm) as product_height_cm,
        to_number(product_width_cm) as product_width_cm,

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
        partition by product_id
        order by _loaded_at desc, _source_file desc
    ) = 1

)

select * from deduplicated
