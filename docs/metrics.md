# Metrics

_Status: agreed 2026-12-04. Every KPI in the Phase 7 marts and in Power BI is defined
here. A mart column that is not in this file is not a KPI._

## Conventions (apply to every KPI unless the KPI says otherwise)

| Convention | Rule | Why |
|---|---|---|
| Sales order | `has_items` and `order_status` not in (`canceled`, `unavailable`) | A canceled order is not revenue. Orders still in progress (`shipped`, `invoiced`, `processing`, `approved`) count. Of 99,441 orders, 98,199 are sales orders. Excluded: 1,234 canceled or unavailable orders (467 of them have items, R$108,026, 0.7% of GMV) and 8 other orders without items (D6). |
| Revenue | `gross_merchandise_value` = item price + freight (D7) | Payments include instalment interest and rounding; they are reported separately, never as revenue. |
| Date | Purchase date (`purchase_date` → `dim_date`) | One date for every KPI, so sales, delivery and satisfaction for "March" describe the same orders. |
| Reporting window | 2017-01-01 to 2018-08-31 (`dim_date.is_in_reporting_window`, D11) | The months with dense data. Marts keep every date; the window is the default Power BI filter, not a mart filter, so marts always reconcile to the facts. |
| Customer | The person, `customer_unique_id` (D3) | `customer_id` is a per-order key. |
| Customer location | State on the order (order time), not the person's latest state | A sale belongs to where it was shipped. 250 people used more than one zip prefix. |
| Repeat | A new checkout, not a new order: orders placed in the same second are one purchase (D3) | Olist splits some checkouts into several orders. |
| Date-quality issues | A flagged order drops out only of the KPI its bad dates break (D8) | Durations are null when their timestamps are in an impossible order. |

### Storing measures: sums and counts only

Marts store **additive sums and counts**, never averages or rates. Power BI computes every
ratio as a sum divided by a sum at the level being viewed. An average of daily averages
is wrong whenever days have different volumes; a ratio of sums is always right.

Three counts are additive only within their own mart's grain and are marked
**non-additive across** a dimension:

- **Orders by category or by product:** an order with items from 2 categories counts once
  in each (786 orders, 0.8% of orders with items). This is why category figures live in
  their own mart with GMV and items only.
- **Orders by seller:** an order with items from 2 sellers counts once for each.
- **People:** a person active in 2 months counts once in each month.

## Sales — `mart_sales` (day × customer state), `mart_sales_by_category` (day × customer state × category)

| KPI | Formula | Notes |
|---|---|---|
| Orders | `sum(order_count)` | Sales orders. |
| GMV | `sum(gross_merchandise_value)` | Revenue, BRL. |
| Average order value (AOV) | `sum(gross_merchandise_value) / sum(order_count)` | |
| Items per order | `sum(item_count) / sum(order_count)` | |
| Freight share | `sum(freight_total) / sum(gross_merchandise_value)` | |
| Canceled orders | `sum(canceled_order_count)` | `canceled` + `unavailable`, by purchase date. |
| Cancellation rate | `sum(canceled_order_count) / sum(placed_order_count)` | `placed_order_count` = every order, any status. |
| Period over period | GMV or orders this period vs the same-length previous period | Computed in Power BI with `dim_date`; nothing stored. |
| GMV by category | `sum(gross_merchandise_value)` in `mart_sales_by_category` | Category = `dim_products.product_category_name_english` (D5). No order count in this mart (see above). |

## Customers — `mart_customers` (person)

Only sales orders count, so a person whose only order was canceled is not a customer.
`dim_customers` describes every person and counts every order (attempts); these marts count
purchases.

| KPI | Formula | Notes |
|---|---|---|
| Customers | `count(*)` in `mart_customers` | People with at least one sales order. |
| Repeat-purchase rate | `count_if(is_repeat_buyer) / count(*)` | `is_repeat_buyer` = 2 or more sales checkouts. |
| Cohort | Month of the person's first sales order | |
| Cohort size | `count(*)` by `cohort_month` | |
| Lifetime value (LTV) by cohort | `sum(gross_merchandise_value) / count(*)` by `cohort_month` | GMV to date, not profit. Later cohorts have had less time to buy again, so compare cohorts of similar age. |

Month-by-month retention (a cohort × months-since-first-purchase table) is out of scope
for now: month-1 retention is about 0.5%, so the repeat-purchase rate and LTV by cohort
tell the story.

## Products — `mart_products` (product)

| KPI | Formula | Notes |
|---|---|---|
| Items sold | `sum(item_count)` | Items on sales orders. |
| GMV | `sum(gross_merchandise_value)` | |
| Average item price | `sum(price_total) / sum(item_count)` | Excludes freight. |
| Price band | From the product's average item price on sales orders: under 50, 50–100, 100–200, 200–500, 500 and over (BRL, `price_band_edges` var); `no sales` for the 222 products sold only on canceled or unavailable orders | A product attribute, so a product stays in one band. Sort by `price_band_sort`. |
| Average review score | `sum(review_score_total) / sum(reviewed_item_count)` | Each item carries its order's review score. |
| Orders containing the product | `order_count` | Non-additive across products. |

## Sellers — `mart_sellers` (seller × purchase month)

| KPI | Formula | Notes |
|---|---|---|
| GMV, items | `sum(gross_merchandise_value)`, `sum(item_count)` | Seller's own items only. |
| Orders | `sum(order_count)` | Non-additive across sellers. |
| Late rate | `sum(late_order_count) / sum(measurable_order_count)` | An order's lateness counts against every seller in it. |
| Average review score | `sum(review_score_total) / sum(reviewed_order_count)` | |

## Delivery — `mart_delivery_performance` (day × customer state)

| KPI | Formula | Notes |
|---|---|---|
| Late rate | `sum(late_order_count) / sum(measurable_order_count)` | D9: delivered orders with a valid delivery date only. |
| On-time rate | `1 - late rate` | |
| Average delivery days | `sum(delivery_days_total) / sum(measurable_order_count)` | Purchase to delivery. |
| Average approval days | `sum(approval_days_total) / sum(approved_order_count)` | Purchase to payment approval. |
| Average days vs estimate | `sum(days_vs_estimate_total) / sum(measurable_order_count)` | Negative = early. |

## Satisfaction — `mart_customer_satisfaction` (day × customer state × review score × delivery status)

Every order with a review counts, whatever its status: a customer whose order was
canceled still rated the experience.

| KPI | Formula | Notes |
|---|---|---|
| Reviewed orders | `sum(reviewed_order_count)` | |
| Average review score | `sum(review_score * reviewed_order_count) / sum(reviewed_order_count)` | Order score = latest review when an order has several. |
| Score distribution | `reviewed_order_count` by `review_score` | |
| Share with a comment | `sum(commented_order_count) / sum(reviewed_order_count)` | |
| Score vs lateness | Average score by `delivery_status` (`on_time`, `late`, `not_measurable`) | |
