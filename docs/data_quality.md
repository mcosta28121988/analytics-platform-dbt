# Data quality

How the dbt project is tested, what each kind of test protects against, and which test
guards each known fanout and aggregation risk. KPI definitions are in
[metrics.md](metrics.md); the data issues referenced as D1-D11 are in
[phase0_findings.md](phase0_findings.md).

## Test inventory

334 tests on 28 models, plus source freshness and enforced contracts on the 7 marts.

| Test | Count | Protects against |
|---|---:|---|
| `not_null` | 173 | A key or required value silently missing |
| `relationships` | 38 | Orphans: a fact row whose dimension member does not exist |
| `expression_is_true` | 33 | Row-level business rules broken: a part larger than its whole, a total that is not the sum of its parts, a validity interval going backwards |
| `unique` | 24 | Duplicate rows on a single-column primary key |
| `accepted_range` | 20 | Values outside their valid range: negative money or durations, counts below 1, dates after the dataset ends |
| Reconciliation (singular) | 19 | Rows or money lost or doubled between one layer and the layer below |
| `unique_combination_of_columns` | 17 | Duplicate rows on a composite grain (day x state, seller x month) |
| `accepted_values` | 10 | An unexpected status, payment type or category label |

`accepted_range`, `unique_combination_of_columns` and `expression_is_true` are generic
tests written in `transform/tests/generic/` instead of taking a package dependency.

Two further controls are not tests:

- **Model coverage** (`scripts/check_model_coverage.py`, in pre-commit): every model and
  every listed column has a description, and every model has a primary-key test.
- **Contracts** on the 7 marts: the column names and data types Power BI reads are
  declared, and a build that would change them fails before the table is replaced.

## Strategy by layer

| Layer | What is tested | Why there |
|---|---|---|
| Sources | Freshness on `orders` (warn after 30 h, error after 54 h) | The daily feed must keep arriving (ADR 0003) |
| Staging | Primary key, not null, relationships between sources, accepted values and ranges | This is where the source contract is checked: anything wrong in RAW surfaces here, once |
| Intermediate | Grain (one row per order) and reconciliation of every aggregation against staging | Aggregations and joins are where rows get lost or doubled |
| Marts | Primary key or composite grain, relationships to dimensions, business rules, contracts, reconciliation against the facts and against staging | Power BI reads these; they must agree with each other and with the source |

### Severity

Every test fails the build, except five that warn. They report values that are real
but odd, documented in the findings and kept as delivered:

- 4 `accepted_range` tests on D10 values: zero payments, zero instalments, products
  weighing 0 g and shipping limits in 2020.
- 1 `relationships` test on D5: two product categories that have no English name in
  Olist's translation file. The `product_category_translations_added` seed fills those
  in for `dim_products`.

A warning that becomes a failure would mean the data changed, not the rule.

### Failing rows are stored

The reconciliation tests run with `store_failures`: each writes its result to a table in
`<schema>_test_failures`, for example `dbt_<developer>_test_failures` in development,
replaced on every run. A passing test leaves an empty table; a failing one leaves the
rows that explain the failure, so the investigation starts from a query, not a rerun:

```sql
select * from olist_analytics_dev.dbt_<developer>_test_failures.assert_orders_enriched_has_no_fanout;
```

Each reconciliation test returns one column per side of the comparison
(`staging_item_count`, `aggregated_item_count`), so the stored row reads on its own.

## Fanout and aggregation risks

The dataset has several one-to-many relationships that inflate counts and money when
joined at the wrong grain. Each risk and the tests that guard it:

| Risk | Where it could happen | Guarded by |
|---|---|---|
| An order has several reviews, and a review can cover several orders (D1, D2) | Joining reviews to orders | Reviews are aggregated to order grain first (`int_order_reviews_aggregated_to_orders`); `assert_order_reviews_aggregate_reconciles`; `unique` on `int_orders_enriched.order_id`; `assert_orders_enriched_has_no_fanout` |
| An order has several payment lines | Joining payments to orders | `int_order_payments_aggregated_to_orders`; `assert_order_payments_aggregate_reconciles`; `assert_orders_enriched_has_no_fanout` (payment totals) |
| An order has several items | Joining items to orders | `int_order_items_aggregated_to_orders`; `assert_order_items_aggregate_reconciles`; `assert_orders_enriched_has_no_fanout` (GMV) |
| `customer_id` is created per order, so one person has several (D3) | Counting customers or repeat buyers | `int_customer_orders` maps orders to `customer_unique_id`; `assert_customer_orders_reconciles`; `assert_dim_customers_reconciles`; `assert_customer_marts_reconcile` |
| One order can include items from several sellers | Summing seller order counts | `mart_sellers` counts each seller-order pair once and documents order counts as non-additive across sellers; `assert_mart_sellers_reconciles` checks the distinct pairs |
| One order can include items from several categories | Order counts by category | `mart_sales_by_category` stores item counts and money only; `assert_sales_marts_reconcile` checks it carries the same GMV as `mart_sales` |
| RAW holds every version of an order (ADR 0003) | Reading RAW without taking the latest version | `latest_version` macro in every staging model; `unique` on each staging key; `assert_order_status_history_reconciles` (exactly one current status per order, equal to `fct_orders`) |
| An incremental run misses an order's status change | `fct_order_items` merge | `assert_fct_order_items_reconciles` (one row per staging item, GMV equal to `fct_orders`); `assert_sales_order_flag_matches` (item and order agree on `is_sales_order`) |
| Item-level and order-level facts disagree | Marts built from different facts | `assert_fct_order_items_reconciles`; `assert_sales_marts_reconcile`; `assert_mart_products_reconciles` |
| Ratios averaged across rows (an average of averages) | Power BI measures | Marts store numerators and denominators only (metrics.md); `expression_is_true` keeps each part within its whole (late <= measurable <= orders, score total between 1x and 5x the review count) |
| A column renamed or retyped under Power BI | Any mart change | Contracts on the 7 marts |

## Demonstration: a fanout caught before it reaches a mart

To check that these controls work, a realistic mistake was injected into
`int_orders_enriched` in a throwaway schema: the review aggregate was joined back to
the raw reviews, as someone would do to pick up `review_id`. Orders with more than one
review were duplicated.

**What the mistake does.** 551 extra rows (99,972 instead of 99,421 orders), GMV
inflated by R$72,319.08 (0.46%) and payments by R$72,548.62. Small enough to look
plausible on a dashboard.

**`dbt build`.** Two tests on `int_orders_enriched` failed: `unique` on `order_id` and
`assert_orders_enriched_has_no_fanout`, whose stored row showed both order counts and
both GMV totals side by side. dbt skipped every model downstream, so no fact or mart
was built from the inflated data.

**Defence in depth.** With every model built anyway and the intermediate tests left
out, 7 mart-level tests still failed: `unique` on `fct_orders.order_id` and
`customer_id`, and the reconciliations that compare a fact or a mart with staging
(`assert_fct_orders_reconciles`, `assert_fct_order_items_reconciles`,
`assert_sales_marts_reconcile`, `assert_mart_products_reconciles`,
`assert_mart_sellers_reconciles`).

**What did not catch it.** The business rules and the mart-to-mart reconciliations
passed. A duplicated order keeps "late <= measurable" true, and two models built from
the same inflated fact still agree with each other. Only a comparison with the layer
below (ultimately staging) detects a fanout, which is why every layer reconciles
downward and not only sideways.

## Running the checks

```powershell
cd transform
dbt build                                  # models and all tests, in dependency order
dbt test --select "path:tests/reconciliation"
dbt source freshness
python ..\scripts\check_model_coverage.py  # also runs in pre-commit
```
