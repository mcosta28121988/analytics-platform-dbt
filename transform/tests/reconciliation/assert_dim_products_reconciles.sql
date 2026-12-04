-- dim_products must keep every staging product exactly once, and the
-- 'unknown' category must cover exactly the products without a category
-- (D5). Returns a row on mismatch.

with staging as (

    select
        count(*) as product_count,
        count_if(product_category_name is null) as no_category_count
    from {{ ref('stg_olist__products') }}

),

dimension as (

    select
        count(*) as product_count,
        count(distinct product_id) as distinct_product_count,
        count_if(product_category_name_english = 'unknown') as unknown_count
    from {{ ref('dim_products') }}

)

select
    staging.product_count as staging_product_count,
    dimension.product_count as dimension_product_count,
    dimension.distinct_product_count,
    staging.no_category_count,
    dimension.unknown_count
from staging
cross join dimension
where
    staging.product_count != dimension.product_count
    or dimension.product_count != dimension.distinct_product_count
    or staging.no_category_count != dimension.unknown_count
