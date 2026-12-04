-- dim_sellers must keep every staging seller exactly once, and every seller
-- that sold an item must have its first and last order dates in the right
-- order. Returns a row on mismatch.

with staging as (

    select count(*) as seller_count
    from {{ ref('stg_olist__sellers') }}

),

dimension as (

    select
        count(*) as seller_count,
        count(distinct seller_id) as distinct_seller_count,
        count_if(first_order_date > last_order_date) as dates_out_of_order
    from {{ ref('dim_sellers') }}

)

select
    staging.seller_count as staging_seller_count,
    dimension.seller_count as dimension_seller_count,
    dimension.distinct_seller_count,
    dimension.dates_out_of_order
from staging
cross join dimension
where
    staging.seller_count != dimension.seller_count
    or dimension.seller_count != dimension.distinct_seller_count
    or dimension.dates_out_of_order > 0
