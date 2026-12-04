-- Aggregating reviews to order grain must keep every review and every
-- reviewed order. Returns a row on mismatch.

with staging as (

    select
        count(*) as review_count,
        count(distinct order_id) as order_count
    from {{ ref('stg_olist__order_reviews') }}

),

aggregated as (

    select
        sum(review_count) as review_count,
        count(*) as order_count
    from {{ ref('int_order_reviews_aggregated_to_orders') }}

)

-- one column per side, so a failure can be stored as a table
select
    staging.review_count as staging_review_count,
    aggregated.review_count as aggregated_review_count,
    staging.order_count as staging_order_count,
    aggregated.order_count as aggregated_order_count
from staging
cross join aggregated
where
    staging.review_count <> aggregated.review_count
    or staging.order_count <> aggregated.order_count
