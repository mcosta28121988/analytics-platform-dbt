-- One row per product (metrics.md), with lifetime sales from the items of
-- sales orders. Every product in dim_products is kept: the 222 products that
-- only appeared on canceled or unavailable orders have zero sales and the
-- price band 'no sales'. Each item carries its order's review score, so a
-- product's average score = review_score_total / reviewed_item_count.

with products as (

    select
        product_id,
        product_category_name_english,
        category_name_source,
        product_photo_count,
        product_weight_g
    from {{ ref('dim_products') }}

),

sales_items as (

    select
        order_id,
        product_id,
        price,
        freight_value,
        gross_merchandise_value
    from {{ ref('fct_order_items') }}
    where is_sales_order

),

orders as (

    select
        order_id,
        review_score
    from {{ ref('fct_orders') }}

),

product_sales as (

    select
        sales_items.product_id,
        count(*) as item_count,
        count(distinct sales_items.order_id) as order_count,
        sum(sales_items.price) as price_total,
        sum(sales_items.freight_value) as freight_total,
        sum(sales_items.gross_merchandise_value) as gross_merchandise_value,
        count(orders.review_score) as reviewed_item_count,
        sum(orders.review_score) as review_score_total,
        -- only to pick the price band; the mart stores sums, not averages
        avg(sales_items.price) as average_item_price
    from sales_items
    inner join orders
        on sales_items.order_id = orders.order_id
    group by 1

),

final as (

    select
        -- ids
        products.product_id,

        -- strings
        products.product_category_name_english,
        products.category_name_source,
        {{ price_band('product_sales.average_item_price') }} as price_band,

        -- numerics: price band sort order for Power BI
        {{ price_band_sort('product_sales.average_item_price') }}
            as price_band_sort,

        -- numerics: listing attributes
        products.product_photo_count,
        products.product_weight_g,

        -- numerics: lifetime sales, sales orders only (additive across
        -- products, except order_count)
        coalesce(product_sales.item_count, 0) as item_count,
        coalesce(product_sales.order_count, 0) as order_count,
        coalesce(product_sales.price_total, 0) as price_total,
        coalesce(product_sales.freight_total, 0) as freight_total,
        coalesce(
            product_sales.gross_merchandise_value, 0
        ) as gross_merchandise_value,
        coalesce(product_sales.reviewed_item_count, 0) as reviewed_item_count,
        coalesce(product_sales.review_score_total, 0) as review_score_total

    from products
    left join product_sales
        on products.product_id = product_sales.product_id

)

select * from final
