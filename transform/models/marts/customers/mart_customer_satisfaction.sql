-- Review scores per purchase day, customer state, score and delivery status
-- (metrics.md). Every reviewed order counts, whatever its status: a customer
-- whose order was canceled still rated the experience. The score is the
-- order's latest review. delivery_status lets Power BI compare scores of
-- late and on-time orders.

with reviewed_orders as (

    select
        purchase_date,
        customer_state,
        review_score,
        has_review_comment,
        case
            when is_late then 'late'
            when not is_late then 'on_time'
            else 'not_measurable'
        end as delivery_status
    from {{ ref('fct_orders') }}
    where has_review

),

daily_satisfaction as (

    select
        -- dimensions: the grain
        purchase_date,
        customer_state,
        review_score,
        delivery_status,

        -- numerics: counts (additive)
        count(*) as reviewed_order_count,
        count_if(has_review_comment) as commented_order_count

    from reviewed_orders
    group by 1, 2, 3, 4

)

select * from daily_satisfaction
