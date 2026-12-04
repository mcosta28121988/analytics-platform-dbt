-- One row per product, with an English category name for reporting (D5).
-- The English name comes from Olist's translation first, then from our seed
-- for the 2 categories Olist does not translate, and is 'unknown' when the
-- product has no category. category_name_source records which one applied,
-- so our own additions stay visible in every report.

with products as (

    select
        product_id,
        product_category_name,
        product_name_length,
        product_description_length,
        product_photo_count,
        product_weight_g,
        product_length_cm,
        product_height_cm,
        product_width_cm
    from {{ ref('stg_olist__products') }}

),

olist_translations as (

    select
        product_category_name,
        product_category_name_english
    from {{ ref('stg_olist__product_category_translations') }}

),

added_translations as (

    select
        product_category_name,
        product_category_name_english
    from {{ ref('product_category_translations_added') }}

),

final as (

    select
        -- ids
        products.product_id,

        -- strings
        -- Portuguese name as delivered: null when the product has no category
        products.product_category_name,
        coalesce(
            olist_translations.product_category_name_english,
            added_translations.product_category_name_english,
            'unknown'
        ) as product_category_name_english,
        case
            when olist_translations.product_category_name is not null
                then 'olist'
            when added_translations.product_category_name is not null
                then 'added'
            when products.product_category_name is null
                then 'no_category'
        end as category_name_source,

        -- numerics: listing quality
        products.product_name_length,
        products.product_description_length,
        products.product_photo_count,

        -- numerics: package size
        products.product_weight_g,
        products.product_length_cm,
        products.product_height_cm,
        products.product_width_cm

    from products
    left join olist_translations
        on
            products.product_category_name
            = olist_translations.product_category_name
    left join added_translations
        on
            products.product_category_name
            = added_translations.product_category_name

)

select * from final
