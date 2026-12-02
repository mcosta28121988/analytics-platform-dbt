-- One row per review per order. review_id alone is not unique: 789 reviews
-- cover several orders (D1), so the key is review_id + order_id.
-- Free text: whitespace-only titles/messages become null, so "has a comment"
-- means real text. The text itself is kept as written.

with source as (

    select * from {{ source('olist', 'order_reviews') }}

),

renamed as (

    select
        -- ids
        review_id || '-' || order_id as order_review_id,
        review_id,
        order_id,

        -- strings: trim spaces, tabs and line breaks; empty becomes null
        nullif(
            trim(review_comment_title, ' \t\r\n'), ''
        ) as review_title,
        nullif(
            trim(review_comment_message, ' \t\r\n'), ''
        ) as review_message,

        -- numerics: 1 (worst) to 5 (best)
        to_number(review_score) as review_score,

        -- dates: the survey is sent at midnight, so it is a date
        to_date(
            review_creation_date, 'YYYY-MM-DD HH24:MI:SS'
        ) as review_sent_date,

        -- timestamps
        to_timestamp_ntz(
            review_answer_timestamp, 'YYYY-MM-DD HH24:MI:SS'
        ) as review_answered_at,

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
        partition by order_review_id
        order by _loaded_at desc, _source_file desc
    ) = 1

)

select * from deduplicated
