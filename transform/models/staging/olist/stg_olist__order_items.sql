-- One row per item in an order. Revenue source: price + freight (D7).
-- order_item_id is built from the natural key (order_id + item_number) so the
-- model has a single-column primary key.

with source as (

    select * from {{ source('olist', 'order_items') }}

),

renamed as (

    select
        -- ids
        order_id || '-' || order_item_id as order_item_id,
        order_id,
        product_id,
        seller_id,

        -- numerics
        to_number(order_item_id) as item_number,
        to_number(price, 10, 2) as price,
        to_number(freight_value, 10, 2) as freight_value,

        -- timestamps: deadline for the seller to hand the item to the carrier
        to_timestamp_ntz(
            shipping_limit_date, 'YYYY-MM-DD HH24:MI:SS'
        ) as shipping_limit_at,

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
        partition by order_item_id
        order by _loaded_at desc, _source_file desc
    ) = 1

)

select * from deduplicated
