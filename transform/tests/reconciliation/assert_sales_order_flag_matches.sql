-- fct_order_items.is_sales_order must agree with its order's flag in
-- fct_orders, so item-based and order-based marts use the same sales.
-- Returns each item whose flag differs.

select
    order_items.order_item_id,
    order_items.is_sales_order as item_flag,
    orders.is_sales_order as order_flag
from {{ ref('fct_order_items') }} as order_items
inner join {{ ref('fct_orders') }} as orders
    on order_items.order_id = orders.order_id
where order_items.is_sales_order != orders.is_sales_order
