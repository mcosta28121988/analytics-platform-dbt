-- fct_order_status_history must give every order exactly one current status,
-- equal to its status in fct_orders, and its periods must chain without gaps
-- (each valid_to is the next valid_from). Returns a row per broken order.

with history as (

    select
        order_id,
        order_status,
        is_current,
        valid_to,
        lead(valid_from) over (
            partition by order_id order by valid_from
        ) as next_valid_from
    from {{ ref('fct_order_status_history') }}

),

per_order as (

    select
        order_id,
        count_if(is_current) as current_count,
        max(iff(is_current, order_status, null)) as current_status,
        count_if(valid_to is distinct from next_valid_from) as broken_links
    from history
    group by 1

)

select
    orders.order_id,
    orders.order_status as fact_status,
    per_order.current_status as history_status,
    per_order.current_count,
    per_order.broken_links
from {{ ref('fct_orders') }} as orders
left join per_order
    on orders.order_id = per_order.order_id
where
    per_order.order_id is null
    or per_order.current_count != 1
    or per_order.current_status != orders.order_status
    or per_order.broken_links > 0
