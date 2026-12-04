-- One row per calendar day from dim_date_start to dim_date_end (D11).
-- Generated in SQL, no package: Snowflake's generator makes a row stream and
-- each row number becomes a day offset from the start date. The generator
-- needs a constant row count, so it makes 10 years of rows and the filter
-- keeps only the configured range.

with day_offsets as (

    select row_number() over (order by seq4()) - 1 as day_offset
    from table(generator(rowcount => 3660))

),

days as (

    select
        dateadd(
            'day', day_offset, '{{ var("dim_date_start") }}'::date
        ) as calendar_date
    from day_offsets

),

dates as (

    select
        -- strings
        to_char(calendar_date, 'YYYY-MM') as year_month,
        monthname(calendar_date) as month_name,
        dayname(calendar_date) as day_name,

        -- numerics
        year(calendar_date) as year_number,
        quarter(calendar_date) as quarter_number,
        month(calendar_date) as month_number,
        weekiso(calendar_date) as iso_week_number,
        day(calendar_date) as day_of_month,
        dayofweekiso(calendar_date) as iso_day_of_week,

        -- booleans
        coalesce(dayofweekiso(calendar_date) in (6, 7), false) as is_weekend,
        coalesce(
            calendar_date
            between '{{ var("reporting_window_start") }}'::date
            and '{{ var("reporting_window_end") }}'::date,
            false
        ) as is_in_reporting_window,

        -- dates: calendar_date is the primary key
        calendar_date,
        -- Monday, computed from the ISO day so it doesn't depend on the
        -- session's WEEK_START setting the way date_trunc('week') does
        dateadd(
            'day', 1 - dayofweekiso(calendar_date), calendar_date
        ) as week_start_date,
        date_trunc('month', calendar_date) as month_start_date,
        date_trunc('quarter', calendar_date) as quarter_start_date,
        date_trunc('year', calendar_date) as year_start_date

    from days
    where calendar_date <= '{{ var("dim_date_end") }}'::date

)

select * from dates
