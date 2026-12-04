# Model plan: intermediate, core and marts (Phases 5–7)

_Status: proposed, 2026-12-02. Written before the build so each layer's design can be
reviewed on its own. Decision references (D1–D12) point to [phase0_findings.md](phase0_findings.md)._

```
staging (8 views) → intermediate (Phase 5) → core dims/facts (Phase 6) → marts (Phase 7) → Power BI
```

Each layer reads only from the layer below it, so lineage always flows left to right.

## Phase 5: intermediate (views)

Purpose: remove fanout risk (D2). Every child table is aggregated to order grain
*before* it is joined to orders.

| Model | Grain | Logic |
|---|---|---|
| `int_order_items_aggregated_to_orders` | order | item count, distinct products and sellers, `items_subtotal`, `freight_total`, gross merchandise value (GMV, D7) |
| `int_order_payments_aggregated_to_orders` | order | payment total, payment line count, main payment type (largest value), max instalments, `has_voucher_payment` |
| `int_order_reviews_aggregated_to_orders` | order | review count, review score (latest answered review wins, D1), `has_review_comment` |
| `int_orders_enriched` | order | orders left-joined to the three aggregates; `has_items` / `has_payment` (D6); date-validity flags (D8); delivery durations in days; `is_late` (D9); payment minus GMV and `payment_reconciliation_status` (D7) |
| `int_customer_orders` | order | order mapped to the person (`customer_unique_id`), `customer_order_number`, `customer_purchase_number` (same-second orders are one checkout), `is_repeat_order` (D3) |

Checks:
- `int_orders_enriched` has exactly one row per order in `stg_olist__orders` (no fanout).
- GMV and payment totals reconcile to the staging sums.
- Payment/GMV differences explained and documented (done: see Phase 5 refinements in phase0_findings.md).
- Every order and every person kept in `int_customer_orders`; one first order per person.

## Phase 6: core star schema (tables)

| Model | Grain | Notes |
|---|---|---|
| `dim_customers` | person (`customer_unique_id`) | latest location, first and last order, cohort month, lifetime order count |
| `dim_products` | product | English category; null category → `unknown`; seed for the 2 missing translations (D5) |
| `dim_sellers` | seller | location, first sale date |
| `dim_date` | day, 2016-01-01 to 2018-12-31 (D11) | calendar attributes for period comparisons |
| `fct_orders` | order | status, dates, GMV, payment value, item count, delivery days, `is_late`, review score, quality flags |
| `fct_order_items` | order item | price, freight, product, seller, purchase date; product and seller analysis |

Design decisions:
- **Natural keys, no surrogate keys.** Olist ids are unique, stable strings and there is no
  history tracking yet. Revisit if a snapshot introduces versioned rows (Phase 8).
- **Unknown members.** Phase 0 found 0 orphan foreign keys; the only unknown case is the
  missing product category (`unknown`). Fact-to-dimension relationship tests guard this.
- **Measure additivity** is documented per column: GMV and freight are additive; delivery
  days and review score are non-additive (average only).

## Phase 7: business marts (tables, read by Power BI)

| Mart | Grain | Business questions |
|---|---|---|
| `mart_sales` | day × customer state | orders, GMV, average order value, items per order, cancellations, period-over-period |
| `mart_sales_by_category` | day × customer state × category | GMV and items by category (no order count: an order can span categories) |
| `mart_customers` | person with a sales order | repeat-purchase rate, lifetime GMV, lifetime value by cohort |
| `mart_products` | product | revenue and volume, price band, review score |
| `mart_sellers` | seller × month | GMV, orders, late rate, review score |
| `mart_delivery_performance` | day × customer state | on-time rate, average delivery and approval time (D9) |
| `mart_customer_satisfaction` | day × customer state × score × delivery status | score distribution, share with comments, score vs lateness |

Every KPI is defined in `docs/metrics.md`: formula, grain, exclusions (D6 orders without
items, D8 flagged dates), date logic (purchase date by default) and the default reporting
window, 2017-01-01 to 2018-08-31 (D11). Marts are tested by reconciling back to the facts.

## Phase 8 additions on top of these models (done, ADR 0003)

- `fct_order_items` is incremental: merge on `order_item_id`, reprocessing the items of
  orders that received a new version since the last run (3-day lookback).
- Order-status history as `fct_order_status_history`, built from every raw version
  (`stg_olist__order_versions`) instead of a dbt snapshot: raw already keeps every version
  with its business date.
- `latest_version` macro for the deduplication block of the staging models.

## Choices made (2026-12-04)

1. `mart_sales` grain: **daily**. Power BI rolls up to any period through `dim_date`.
2. Seller analysis: **separate `mart_sellers`**, so each mart answers one question at one grain.
3. Categories: **own mart** (`mart_sales_by_category`) with GMV and items only. 786 orders (0.8%)
   have items in more than one category, so an order count by category overcounts.
4. Sales scope: canceled and unavailable orders are **not** sales (see `docs/metrics.md`).
5. Facts carry the customer state at order time, so sales are attributed to where they shipped.
6. No monthly retention mart for now: month-1 retention is about 0.5%, so repeat rate and LTV
   by cohort (both from `mart_customers`) cover the customer questions.
