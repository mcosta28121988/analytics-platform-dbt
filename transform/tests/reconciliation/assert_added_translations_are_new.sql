-- The seed may only add English names for categories that Olist's own
-- translation file does not cover; it must never override one of Olist's
-- names (D5). Returns each seed row that already exists in the source.

with added_translations as (

    select product_category_name
    from {{ ref('product_category_translations_added') }}

),

olist_translations as (

    select product_category_name
    from {{ ref('stg_olist__product_category_translations') }}

)

select added_translations.product_category_name
from added_translations
inner join olist_translations
    on
        added_translations.product_category_name
        = olist_translations.product_category_name
