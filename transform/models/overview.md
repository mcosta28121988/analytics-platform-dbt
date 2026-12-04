{% docs __overview__ %}
# Olist analytics platform

dbt project for the [Olist Brazilian E-Commerce dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)
(~100k orders, 2016-2018) on Snowflake. Raw data arrives as a simulated daily feed
(ADR 0003) and is modelled into a star schema and business marts for Power BI.

## Layers

| Layer | Materialization | What it does |
|---|---|---|
| `stg_olist__*` | view | One model per raw table: typed, renamed, latest version per key. Nothing else. |
| `int_*` | view, or table when read often (docs/performance.md) | Aggregates to order grain, data-quality flags, the customer-to-person mapping. |
| `dim_*`, `fct_*` | table (`fct_order_items` incremental) | Star schema with natural keys. |
| `mart_*` | table, enforced contract | KPI tables Power BI reads: sums and counts only. |

## Where to start

- **Order grain:** `fct_orders`, one row per order. Item grain: `fct_order_items`.
  Status changes over time: `fct_order_status_history`.
- **KPIs:** every metric is defined in `docs/metrics.md`. A sale is an order with
  items that is not canceled or unavailable (`is_sales_order`).
- **Ratios** (AOV, late rate, average score) are not stored. Each mart stores the
  numerator and denominator, so a ratio is always a sum divided by a sum.
- **Data issues** found in profiling (D1-D11 in `docs/phase0_findings.md`) are
  flagged, not corrected; the descriptions cite them.

## Quality controls

Every model has a primary-key test and documented columns (checked in pre-commit).
Reconciliation tests compare each layer with the one below it, so a lost or
duplicated row fails the build before it reaches a mart. The strategy and the
fanout risks each test guards are in `docs/data_quality.md`.
{% enddocs %}
