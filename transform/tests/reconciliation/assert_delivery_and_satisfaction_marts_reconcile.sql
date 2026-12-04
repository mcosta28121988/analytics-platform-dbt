-- mart_delivery_performance must equal the sales orders in fct_orders
-- (counts and duration totals), and mart_customer_satisfaction must equal
-- the reviewed orders (counts, comments and score total), so the marts and
-- the facts give the same late rate and average score. Returns a row on
-- mismatch.

with fact_delivery as (

    select
        count(*) as order_count,
        count_if(is_delivery_measurable) as measurable_order_count,
        count_if(is_late) as late_order_count,
        coalesce(sum(delivery_days), 0) as delivery_days_total,
        coalesce(sum(approval_days), 0) as approval_days_total
    from {{ ref('fct_orders') }}
    where is_sales_order

),

mart_delivery as (

    select
        sum(order_count) as order_count,
        sum(measurable_order_count) as measurable_order_count,
        sum(late_order_count) as late_order_count,
        sum(delivery_days_total) as delivery_days_total,
        sum(approval_days_total) as approval_days_total
    from {{ ref('mart_delivery_performance') }}

),

fact_reviews as (

    select
        count(*) as reviewed_order_count,
        count_if(has_review_comment) as commented_order_count,
        sum(review_score) as review_score_total
    from {{ ref('fct_orders') }}
    where has_review

),

mart_reviews as (

    select
        sum(reviewed_order_count) as reviewed_order_count,
        sum(commented_order_count) as commented_order_count,
        sum(review_score * reviewed_order_count) as review_score_total
    from {{ ref('mart_customer_satisfaction') }}

)

select
    fact_delivery.order_count as fact_orders,
    mart_delivery.order_count as mart_orders,
    fact_delivery.late_order_count as fact_late,
    mart_delivery.late_order_count as mart_late,
    fact_reviews.reviewed_order_count as fact_reviewed,
    mart_reviews.reviewed_order_count as mart_reviewed,
    fact_reviews.review_score_total as fact_score_total,
    mart_reviews.review_score_total as mart_score_total
from fact_delivery
cross join mart_delivery
cross join fact_reviews
cross join mart_reviews
where
    fact_delivery.order_count != mart_delivery.order_count
    or fact_delivery.measurable_order_count
    != mart_delivery.measurable_order_count
    or fact_delivery.late_order_count != mart_delivery.late_order_count
    or fact_delivery.delivery_days_total != mart_delivery.delivery_days_total
    or fact_delivery.approval_days_total != mart_delivery.approval_days_total
    or fact_reviews.reviewed_order_count != mart_reviews.reviewed_order_count
    or fact_reviews.commented_order_count
    != mart_reviews.commented_order_count
    or fact_reviews.review_score_total != mart_reviews.review_score_total
