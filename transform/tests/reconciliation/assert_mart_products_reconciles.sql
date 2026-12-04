-- mart_products must keep every product once, and its items and GMV must
-- equal the items of sales orders in fct_order_items. Products without sales
-- must be exactly the ones in the 'no sales' band. Returns a row on mismatch.

with products as (

    select count(*) as product_count
    from {{ ref('dim_products') }}

),

fact as (

    select
        count(*) as item_count,
        sum(gross_merchandise_value) as gross_merchandise_value
    from {{ ref('fct_order_items') }}
    where is_sales_order

),

mart as (

    select
        count(*) as product_count,
        sum(item_count) as item_count,
        sum(gross_merchandise_value) as gross_merchandise_value,
        count_if((item_count = 0) != (price_band = 'no sales'))
            as band_mismatches
    from {{ ref('mart_products') }}

)

select
    products.product_count as dim_products,
    mart.product_count as mart_products,
    fact.item_count as fact_items,
    mart.item_count as mart_items,
    fact.gross_merchandise_value as fact_gmv,
    mart.gross_merchandise_value as mart_gmv,
    mart.band_mismatches
from products
cross join fact
cross join mart
where
    products.product_count != mart.product_count
    or fact.item_count != mart.item_count
    or fact.gross_merchandise_value != mart.gross_merchandise_value
    or mart.band_mismatches > 0
