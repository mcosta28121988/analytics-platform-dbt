-- One row per order that has reviews. 547 orders have more than one review
-- (D1); the score that counts is the latest answered review, and orders whose
-- reviews disagree are flagged instead of hidden.

with reviews as (

    select
        review_id,
        order_id,
        review_title,
        review_message,
        review_score,
        review_sent_date,
        review_answered_at
    from {{ ref('stg_olist__order_reviews') }}

),

latest_reviews as (

    -- Latest answer wins; review_id breaks ties so the result is
    -- deterministic (no ties exist in the current data).
    select
        order_id,
        review_score
    from reviews
    qualify row_number() over (
        partition by order_id
        order by review_answered_at desc, review_id desc
    ) = 1

),

order_totals as (

    select
        order_id,
        count(*) as review_count,
        min(review_score) <> max(review_score) as has_mixed_review_scores,
        boolor_agg(
            review_title is not null or review_message is not null
        ) as has_review_comment,
        min(review_sent_date) as first_review_sent_date,
        max(review_answered_at) as last_review_answered_at
    from reviews
    group by 1

),

aggregated_to_orders as (

    select
        -- ids
        order_totals.order_id,

        -- numerics
        latest_reviews.review_score,
        order_totals.review_count,

        -- booleans
        order_totals.has_mixed_review_scores,
        order_totals.has_review_comment,

        -- dates
        order_totals.first_review_sent_date,

        -- timestamps
        order_totals.last_review_answered_at

    from order_totals
    inner join latest_reviews
        on order_totals.order_id = latest_reviews.order_id

)

select * from aggregated_to_orders
