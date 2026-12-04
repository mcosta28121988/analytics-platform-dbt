-- One row per order and status it passed through, with the business dates the
-- status was valid (ADR 0003). Built from every raw version of the order, not
-- with a dbt snapshot: raw is append-only, so the full history is already
-- there with its business date, and it can be rebuilt at any time.
-- A version that only adds a timestamp (same status) is not a status change,
-- so consecutive versions with the same status collapse into one row.
-- History starts with the opening batch: an order purchased before it shows
-- its state on that date as its first observed status.

with order_versions as (

    select
        order_id,
        order_status,
        _load_date
    from {{ ref('stg_olist__order_versions') }}

),

status_changes as (

    select
        order_id,
        order_status,
        _load_date as valid_from
    from order_versions
    qualify
        lag(order_status) over (
            partition by order_id order by _load_date
        ) is distinct from order_status

),

final as (

    select
        -- ids
        order_id,

        -- strings
        order_status,

        -- numerics: position of this status in the order's history, 1 = first
        row_number() over (
            partition by order_id order by valid_from
        ) as status_sequence,

        -- booleans
        lead(valid_from) over (
            partition by order_id order by valid_from
        ) is null as is_current,

        -- dates: valid_to is the day the next status started (exclusive);
        -- null while this is the order's current status
        valid_from,
        lead(valid_from) over (
            partition by order_id order by valid_from
        ) as valid_to

    from status_changes

)

select * from final
