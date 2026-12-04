-- One row per seller, with location and activity dates.
-- first_order_date and last_order_date use the purchase date of every order
-- that holds one of the seller's items, whatever its status: when an order
-- was placed never changes, while a status can (an order can be canceled
-- later), so the dates stay stable.

with sellers as (

    select
        seller_id,
        seller_zip_code_prefix,
        seller_city,
        seller_state
    from {{ ref('stg_olist__sellers') }}

),

order_items as (

    select
        order_id,
        seller_id
    from {{ ref('stg_olist__order_items') }}

),

orders as (

    select
        order_id,
        purchased_at
    from {{ ref('stg_olist__orders') }}

),

seller_activity as (

    select
        order_items.seller_id,
        min(orders.purchased_at)::date as first_order_date,
        max(orders.purchased_at)::date as last_order_date
    from order_items
    inner join orders
        on order_items.order_id = orders.order_id
    group by 1

),

final as (

    select
        -- ids
        sellers.seller_id,

        -- strings: zip prefix stays text to keep leading zeros (D4)
        sellers.seller_zip_code_prefix,
        sellers.seller_city,
        sellers.seller_state,

        -- dates
        seller_activity.first_order_date,
        seller_activity.last_order_date

    from sellers
    left join seller_activity
        on sellers.seller_id = seller_activity.seller_id

)

select * from final
