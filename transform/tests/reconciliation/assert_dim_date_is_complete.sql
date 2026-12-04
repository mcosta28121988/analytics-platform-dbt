-- dim_date must hold every day of the configured range, with no gaps, and
-- must cover every order's purchase date. Returns a row on mismatch.

with calendar as (

    select
        count(*) as day_count,
        min(calendar_date) as first_date,
        max(calendar_date) as last_date
    from {{ ref('dim_date') }}

),

orders as (

    select
        min(purchased_at::date) as first_purchase_date,
        max(purchased_at::date) as last_purchase_date
    from {{ ref('stg_olist__orders') }}

)

select
    calendar.day_count,
    calendar.first_date,
    calendar.last_date,
    orders.first_purchase_date,
    orders.last_purchase_date
from calendar
cross join orders
where
    calendar.first_date != '{{ var("dim_date_start") }}'::date
    or calendar.last_date != '{{ var("dim_date_end") }}'::date
    or calendar.day_count
    != datediff('day', calendar.first_date, calendar.last_date) + 1
    or orders.first_purchase_date < calendar.first_date
    or orders.last_purchase_date > calendar.last_date
