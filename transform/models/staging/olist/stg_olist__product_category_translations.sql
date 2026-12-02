-- One row per Portuguese product category with its English name.
-- 71 categories from Olist. The 2 untranslated categories (D5) are added
-- from a seed when dim_products is built (Phase 6), not here: staging only
-- reflects the source.

with source as (

    select * from {{ source('olist', 'category_translation') }}

),

renamed as (

    select
        -- strings
        product_category_name,
        product_category_name_english,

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
        partition by product_category_name
        order by _loaded_at desc, _source_file desc
    ) = 1

)

select * from deduplicated
