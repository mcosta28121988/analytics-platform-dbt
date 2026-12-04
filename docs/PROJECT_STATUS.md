# Project status

_Updated at the end of every work session._

## Current phase: 9, data quality and documentation (branch `feature/phase-9-quality`)

### Phase 9: built and validated (2026-12-05), not committed
- [x] Coverage closed: the 4 undocumented id columns in staging described; every column of all 28 models in the warehouse matches its YAML (0 missing either way)
- [x] `scripts/check_model_coverage.py` in pre-commit: every model and listed column has a description and every model a primary-key test (it fails on the old files with exactly the 4 gaps)
- [x] Generic test `expression_is_true`: 33 row-level business rules on facts, dimensions and marts (parts within their whole, GMV = price + freight, `valid_to` > `valid_from`), all checked against the data first (0 violations)
- [x] Enforced contracts on the 7 marts: 67 columns with declared types (counts `number(38,0)`, money and day totals `number(38,2)`); a renamed column fails the build before the table is replaced
- [x] Reconciliation tests store their failing rows in `<schema>_test_failures`; the 3 aggregate reconciliations return one named column per side
- [x] Fanout demonstrated in a throwaway schema: a duplicated review join (551 extra rows, GMV +R$72,319.08) failed 2 intermediate tests and dbt skipped everything downstream; without those, 7 mart-level tests still failed. Business rules and mart-to-mart reconciliations did not catch it (documented)
- [x] `docs/data_quality.md`: test inventory, strategy by layer, severity policy, the 11 fanout and aggregation risks with the tests that guard them
- [x] dbt docs: overview page; site generated (`dbt docs generate`); screenshots in `docs/images/`
- [x] Performance measured from `run_results.json` and query history (`docs/performance.md`): compilation exceeded execution, and `int_orders_enriched` (a view) took a quarter of all test time. It and `int_customer_orders` are now tables: Snowflake execution -22%, compilation -32%, data scanned -30% (two builds each)
- [x] Incremental `fct_order_items` timed against a full refresh: the refresh is faster at 112,649 rows; kept incremental, break-even documented
- [x] Full `dbt build`: 28 models, 334 tests, 1 seed, 0 failures (5 known D10/D5 warnings); ruff, SQLFluff, pre-commit clean
- [ ] Commit, PR into main, merge

### Phase 8: complete (2026-12-04), merged (PR #8)
- [x] Replay window: opening history as of 2018-06-30, daily batches 2018-07-01 to 2018-08-31; `OLIST_RAW.OLIST` rebuilt for the replay
- [x] ADR 0003 (replay semantics) accepted
- [x] `olist_ingest.replay`: opening history + 62 daily batches (64 MB, gitignored), deterministic (byte-identical on regeneration)
- [x] Validated in memory: 99,362 closed orders equal the snapshot, 59 still open on 2018-08-31 keep their last-day state, 20 later orders never emitted; every other row delivered once and unchanged; 128,238 order versions, none going backwards
- [x] Found by the validation: 261 orders handed to the carrier before approval (D8) moved back from `shipped` to `approved`; status is now the furthest lifecycle step reached (ADR 0003)
- [x] Loader: `--next` / `--through` load replay batches in business-date order; the next day comes from RAW (every manifest file present with its row count); refuses to mix with the full snapshot load; `--reset-raw --yes` truncates the 8 tables
- [x] First full load: 63 batches, 442 files reconciled, 128,238 order versions; `--next` afterwards loads nothing
- [x] Found by the first dbt build: 17 reviews referenced orders not in RAW. 59 reviews in the snapshot were answered before their order's purchase; they now arrive on the purchase day at the earliest (ADR 0003). New replay check: nothing arrives before what it references (it fails on the old rule with 51 orphans)
- [x] Found by the reload: PUT never overwrites a staged file, so the regenerated opening batch loaded the old reviews file (reconciliation: 83,909 loaded vs 83,907 expected). Replay files are now staged under names carrying their SHA-256, so changed content always gets a new name
- [x] RAW rebuilt with the corrected batches in three steps (to 07-31, 08-15, 08-31): 63 batches, 0 mismatches; `--next` afterwards loads nothing
- [x] dbt: `latest_version` macro (business date first) in all 8 staging models; `stg_olist__order_versions`; `fct_order_status_history` (127,950 rows; 14,513 orders changed status during the replay); source freshness on orders (30 h warn, 54 h error)
- [x] Incremental `fct_order_items` proven: two incremental runs with zero lookback (the second step reprocessed 7,077 items: 4,850 new, 2,227 whose order changed) equal a full rebuild row for row (112,649 rows, 0 differences)
- [x] Replay vs Phase 7, every difference explained: 20 orders purchased after 2018-08-31 (one sales order, R$166.46); 59 orders still in transit on 2018-08-31 (all delivered late in the snapshot); D8 flags unchanged (1,396)
- [x] Full `dbt build`: 28 models, 301 tests, 1 seed, 0 failures (5 known D10 warnings); ruff, SQLFluff, pre-commit clean
- [x] Commit, PR into main, merge

### Phase 7: complete (2026-12-04), merged (PR #7)
- [x] `docs/metrics.md`: every KPI with formula, grain, exclusions and date logic; marts store sums and counts only
- [x] Decisions: daily sales grain, separate `mart_sellers`, category sales in their own mart, canceled/unavailable orders are not sales (model_plan.md)
- [x] Facts: `customer_state` at order time and `is_sales_order` (rule in the `non_sales_order_statuses` var, one macro)
- [x] `mart_sales` (day × state): 98,199 sales orders, GMV R$15,735,527.03 (equal to staging), 1,234 canceled (1.24%), AOV R$160.24
- [x] `mart_sales_by_category` (day × state × category): GMV and items equal `mart_sales`
- [x] `mart_customers` (person with a sales order): 94,983 customers (1,113 people never had a sales order), 2,637 repeat buyers (2.78%), both equal to a staging query
- [x] Monthly retention mart dropped from scope: month-1 retention of the 2017 cohorts is 0.52%; LTV by cohort comes from `mart_customers`
- [x] `mart_products` (product): all 32,951 products, 112,101 sales items and GMV equal to `fct_order_items`; price bands from the `price_band_edges` var (one macro); 222 products in `no sales`
- [x] `mart_sellers` (seller × month): 3,053 sellers with sales (the other 42 only had canceled or unavailable orders); items and GMV equal the facts; 99,542 seller-order pairs for 98,199 orders, because multi-seller orders count for each seller; late rate 6.69%
- [x] `mart_delivery_performance` (day × state, sales orders): 6,534 late of 96,470 measurable (6.77%, D9), average delivery 12.56 days, 11.88 days before the estimate, approval 0.43 days
- [x] `mart_customer_satisfaction` (day × state × score × delivery status, every reviewed order): 98,673 reviewed orders, average 4.09 (equal to staging); on-time 4.29, late 2.27, 1-star share 6.6% on time vs 53.8% late
- [x] Full `dbt build`: 26 models, 287 tests, 1 seed, 0 failures (5 known D10 warnings); SQLFluff and pre-commit clean
- [x] Commit, PR into main, merge

### Phase 6: complete (2026-12-04), merged (PR #6)
- [x] Seed `product_category_translations_added`: the 2 missing English category names (D5), tested never to override Olist's
- [x] `dim_date`: 1,096 days (2016-01-01 to 2018-12-31), no gaps, covers every purchase date; Monday week start independent of `WEEK_START`
- [x] `dim_products`: 32,951 products (equal to raw); English name from Olist 32,328, seed 13, `unknown` 610; `category_name_source` keeps our additions visible
- [x] `dim_sellers`: 3,095 sellers (equal to staging), location plus first/last order date over all statuses (stable when a status changes later); 42 sellers only had canceled or unavailable orders
- [x] `dim_customers`: 96,096 people (D3), location from the latest order; lifetime orders add up to 99,441; 2,740 repeat customers (same as Phase 5); 250 people used more than one zip prefix; cohorts 2016-09 to 2018-10
- [x] `fct_orders`: 99,441 orders, all statuses kept with D6/D8 flags; GMV R$15,843,553.24 and payments R$16,008,872.12 equal staging; 6,534 late of 96,470 measurable, 3,067 repeat orders (same as Phase 5)
- [x] `fct_order_items`: 112,650 items; price and freight equal staging to the cent; GMV equals `fct_orders`; carries person, status and purchase date so it never needs a fact-to-fact join
- [x] Relationship test from every fact key to its dimension, and from every date to `dim_date`
- [x] Full `dbt build`: 19 models, 227 tests, 1 seed, 0 failures (5 known D10 warnings); SQLFluff and pre-commit clean
- [x] Commit, PR into main, merge

### Phase 5: complete (2026-12-03), merged (PR #5)
- [x] dbt profile reads project-namespaced `DBT_OLIST_*` variables; `scripts/set-user-env.ps1` for the dbt VS Code extension
- [x] 3 aggregates to order grain (items, payments, reviews), each reconciled to staging by a singular test in `tests/reconciliation/`
- [x] `int_orders_enriched`: 99,441 rows, no fanout (order count, GMV and payment totals reconcile); D8 flags; durations; `is_late` (6,534 of 96,470 measurable, 6.77%, matches D9); `payment_reconciliation_status`
- [x] D7 root cause found: 382 was float noise; 25 orders (R$205) are unexplained, the rest is rounding or instalment interest (phase0_findings.md, Phase 5 refinements)
- [x] `int_customer_orders`: every order mapped to the person; same-second orders are one checkout; 2,740 people with more than one purchase
- [x] Full `dbt build`: 13 models, 153 tests, 0 failures (5 known D10 warnings); SQLFluff and pre-commit clean
- [x] Commit, PR into main, merge

### Phase 4: complete (2026-12-02), merged (PR #4)
- [x] 8 staging views, one per raw table: renamed, typed, deduplicated across raw files on the primary key
- [x] Single-column primary keys for composite grains (`order_item_id`, `order_payment_id`, `order_review_id`)
- [x] Strict timestamp parsing (`to_timestamp_ntz` with an explicit format): a new format fails the build instead of becoming null
- [x] Source typos fixed (`*_lenght` → `*_length`, D12); whitespace-only review text → null
- [x] Tests: primary keys, not_null, accepted_values, relationships between staging models, `accepted_range` (own generic test)
- [x] Odd values from D10 as `severity: warn` (5 warnings, all known): 9 payments ≤ 0, 2 lines with 0 instalments, 4 products at 0 g, 4 shipping limits in 2020, 2 categories without translation (13 products)
- [x] Reconciled: row counts equal raw for all 8 tables; item price and freight totals equal raw to the cent
- [x] SQL style: SQLFluff (dbt Labs config) + pre-commit hooks; conventions and deliberate deviations in `transform/README.md`
- [x] Model plan for Phases 5–7 in `docs/model_plan.md`
- [x] Commit, PR into main, merge

### Phase 3: complete (2026-11-26), merged (PR #3)
- [x] dbt Fusion 2.0.11 Snowflake adapter supports key-pair auth (`authenticator: snowflake_jwt`)
- [x] `olist` profile in `~/.dbt/profiles.yml`, values only via `env_var()`; dev target = `OLIST_ANALYTICS_DEV.dbt_mcosta` as `OLIST_TRANSFORMER_DEV`
- [x] `scripts/load-env.ps1` loads `.env` into the PowerShell session (Fusion does not read `.env`)
- [x] `transform/` project: layer materializations (staging/intermediate views, marts tables), `persist_docs`
- [x] 8 raw tables + `_LOAD_AUDIT` declared as sources with descriptions
- [x] 30 source tests pass: not_null keys, within-file uniqueness (`key + _source_file`), 6 relationships
- [x] `dbt debug`, `dbt parse`, `dbt compile` clean (only warning: unused config paths until Phase 4 models exist)
- [x] Negative control: `review_id` alone has 789 duplicates, so the reviews key is `review_id + order_id`
- [x] Commit, PR into main, merge

### Phase 2: complete (2026-11-26), merged (PR #2)
- [x] Ingestion method chosen and documented: internal stage + PUT + COPY INTO (ADR 0001), raw conventions in ADR 0002
- [x] `olist_ingest.load`: header/schema-drift check, PUT, COPY with load metadata, `_LOAD_AUDIT`, markdown report
- [x] 8 files loaded into `OLIST_RAW.OLIST` (geolocation deferred); **8/8 reconcile** with the manifest, see `docs/phase2_load_reconciliation.md`
- [x] Rerun is idempotent: an already-loaded file is reported `ALREADY_LOADED`, RAW count unchanged
- [x] Spot checks match Phase 0 profiling (leading-zero zips 23,995; null categories 610; null delivery dates 2,965; null approvals 160; non-null review messages 40,977; multi-line comments preserved; BOM not leaked)
- [x] `OLIST_TRANSFORMER_DEV` can read the new raw tables (future grants work)
- [x] Commit, PR into main, merge

### Phase 1: complete (2026-11-26), merged (PR #1)
- [x] Infrastructure SQL in `infra/snowflake/` (roles, warehouses, databases, grants, users, resource monitor, verify, teardown)
- [x] `olist_ingest.snowflake_conn`: key-pair connection + privilege smoke test
- [x] snowflake-connector-python 5.2.0 added
- [x] Generate key pair for OLIST_SVC_DEV (outside repo, `%USERPROFILE%\.snowflake\keys\`, encrypted PKCS#8)
- [x] Run scripts 01 → 06 in the trial account; run 07_verify
- [x] Fill SNOWFLAKE_* in `.env`; `python -m olist_ingest.snowflake_conn` succeeds (2026-11-26)
- [x] Least-privilege check: TRANSFORMER_DEV can build in OLIST_ANALYTICS_DEV, is denied on OLIST_ANALYTICS (prod) and on writes to OLIST_RAW
- [x] Commit, PR into main, merge

### Phase 0: complete (2026-11-25)
- Repo skeleton, MIT license, pushed to https://github.com/mcosta28121988/analytics-platform-dbt
- Kaggle snapshot `2026-11-25` downloaded; profiling in `docs/data_inventory.md`
- 12 data decisions in `docs/phase0_findings.md`; ADR 0001 accepted

## Decisions log
| Date | Decision | Where |
|---|---|---|
| 2026-11-25 | Monorepo: ingestion (Python) + transform (dbt) + infra + bi | README |
| 2026-11-25 | Raw data never committed; downloaded via Kaggle API into dated snapshots | download.py |
| 2026-11-25 | Phase 0 data decisions D1–D12 (review key, customer grain, revenue definition, KPI window...) | phase0_findings.md |
| 2026-11-25 | Daily feed simulated by an event-based replay; orchestrated by GitHub Actions | ADR 0001 (accepted) |
| 2026-11-25 | MIT license for code | LICENSE |
| 2026-11-25 | Existing Snowflake **trial** account; all objects prefixed `OLIST_`; infra as idempotent SQL so it can be rebuilt when the trial expires | infra/snowflake |
| 2026-11-25 | Separate prod (`OLIST_ANALYTICS`) and dev/CI (`OLIST_ANALYTICS_DEV`, transient) databases; dev roles have no prod access | 03_databases.sql |
| 2026-11-25 | 4 workload roles (loader, transformer dev/prod, reporter); BI table access via dbt `grants` only | 01, 04 |
| 2026-11-25 | Service user + key-pair (JWT) auth; prod service user deferred to Phase 10 | 05_users.sql |
| 2026-11-25 | 3 XS warehouses, auto-suspend 60 s, statement timeouts; 10-credit monthly resource monitor | 02, 06 |
| 2026-11-26 | Raw columns all VARCHAR; load metadata on every row; header check + ON_ERROR=ABORT | ADR 0002 |
| 2026-11-26 | category_translation loaded as raw (amends ADR 0001); dbt seed holds only our 2 added translations | ADR 0002 R9 |
| 2026-11-26 | Reconciliation persisted in `OLIST_RAW.OLIST._LOAD_AUDIT` + committed markdown report | ADR 0002 R7 |
| 2026-11-26 | Loader owns its objects (file format, stage, tables); account objects stay in infra SQL | ADR 0002 R8 |
| 2026-11-26 | dbt profile outside the repo, env_var() only; `.env` loaded per terminal by scripts/load-env.ps1 | transform/README.md |
| 2026-11-26 | Source uniqueness tested within a file (key + _source_file); cross-file uniqueness in staging | _olist__sources.yml |
| 2026-11-26 | No source freshness until the daily replay (static snapshot would always be stale) | _olist__sources.yml |
| 2026-11-26 | Own generic test `unique_combination_of_columns` instead of the dbt_utils package | tests/generic |
| 2026-12-02 | Staging: one view per source, dedup on primary key (latest load wins), strict casts, D10 oddities as warn-level tests | _olist__models.yml |
| 2026-12-02 | SQLFluff (dbt Labs rules, jinja templater because of dbt Fusion) enforced by pre-commit | transform/.sqlfluff |
| 2026-12-02 | dbt profile uses `DBT_OLIST_*` names, so a user-wide setting for the VS Code extension can't override other projects' `SNOWFLAKE_*` variables | transform/README.md |
| 2026-12-02 | Trial expired: rebuilt the platform in a new Snowflake account from the infra scripts (01–06, no changes needed), re-registered the dev key pair, reloaded RAW (8/8 reconciled), source tests green | infra/snowflake |
| 2026-12-03 | Intermediate models aggregate every child table to order grain before joining; reconciliation as singular tests | models/intermediate |
| 2026-12-03 | Payment differences up to R$0.05 count as rounding (`payment_rounding_tolerance` var) | dbt_project.yml |
| 2026-12-03 | A duration is null when its timestamps are in an impossible order; the order stays, flagged | int_orders_enriched.sql |
| 2026-12-03 | A repeat is a new checkout: orders with the same purchase timestamp share a `customer_purchase_number` | int_customer_orders.sql |
| 2026-12-04 | Raw CSVs stay as delivered; category translation happens in `dim_products`, and `category_name_source` marks our seed additions | dim_products.sql |
| 2026-12-04 | Seller and customer activity dates use every order, any status: the purchase date never changes, a status can | dim_sellers.sql, dim_customers.sql |
| 2026-12-04 | Customer location = latest order; facts keep every order and flag D6/D8 cases, marts decide exclusions | dim_customers.sql, fct_orders.sql |
| 2026-12-04 | `fct_order_items` carries person, status and purchase date, so Power BI never joins one fact to another | fct_order_items.sql |
| 2026-12-04 | Sales = orders with items, not canceled or unavailable; one flag (`is_sales_order`) every mart filters on | metrics.md, dbt_project.yml |
| 2026-12-04 | Marts store sums and counts only; Power BI computes every ratio as a ratio of sums | metrics.md |
| 2026-12-04 | Sales by state use the state on the order, not the person's latest state | fct_orders.sql |
| 2026-12-04 | Dev schema comes from `DBT_OLIST_DEV_SCHEMA` with no default, so a missing value stops dbt instead of building into another developer's schema | transform/README.md |
| 2026-12-04 | Daily feed = replay of the snapshot: opening history as of 2018-06-30, daily batches to 2018-08-31; RAW rebuilt for it | ADR 0003 |
| 2026-12-04 | Order status as of D = furthest lifecycle step reached; untimed statuses (canceled, invoiced...) start on the last event day; reviews arrive when answered, never before their order | ADR 0003 |
| 2026-12-04 | Batches load in business-date order; the next day is derived from RAW; replay files are staged under content-addressed names | ADR 0003, load.py |
| 2026-12-04 | Status history from raw versions, not a dbt snapshot; `fct_order_items` incremental with a 3-day lookback | ADR 0003 |

## Environment notes
- `dbt --version` = 2.0.11, which is **dbt Fusion** (Rust engine, dbt Core v2); key-pair auth confirmed working. 2.0.13 is available (`dbt system update`), not applied yet.
- Kaggle auth: `KAGGLE_API_TOKEN` env var (confirmed in the kaggle 2.2.5 source); legacy `kaggle.json` also works.
- OpenSSL 3.2.4 ships with Git for Windows: `C:\Program Files\Git\usr\bin\openssl.exe`.
- Snowflake account rebuild (done once, 2026-12-02, when the trial expired): run infra 01–06, set `SNOWFLAKE_ACCOUNT` in `.env`, reload with `python -m olist_ingest.load`, then `dbt test --select source:*`. Because the infra is idempotent SQL, the whole rebuild took minutes.
- Load `.env` with `scripts/load-env.ps1` in PowerShell (the Python code reads `.env` on its own). Sourcing it in Git Bash can mangle the key passphrase, which shows up as "Authentication failed. Unspecified".

## Open issues
- kaggle 2.2.5 imports `six` without declaring it; pinned `six` in pyproject.toml (fixed)
- Key-pair gotcha (2026-11-26): an encrypted key with a wrong/missing passphrase surfaces as "Authentication failed. Unspecified"; verify locally by loading the key with `cryptography` first
- ~~COPY load history lasts 64 days; a file restaged after that would load twice~~ resolved in Phase 8: replay files carry their date and SHA-256 in the staged name (ADR 0003)
- ~~Root cause of the 382 payment/item mismatches~~ resolved in Phase 5 (D7, phase0_findings.md)
