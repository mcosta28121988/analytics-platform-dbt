# Performance and cost

Measured on the development target after the replay had loaded every batch (RAW:
46 MB, 580k rows). Every figure below comes from dbt's `run_results.json` or from
Snowflake's query history, not from estimates, except the credit figure, which is
derived from the billing rules (see [Cost](#cost)).

## Setup

| Setting | Value |
|---|---|
| Warehouse | `OLIST_TRANSFORMING_WH`, X-Small, auto-suspend after 60 s |
| dbt threads | 8 |
| Query tag | `dbt_olist_dev` on every dbt query, so a build can be isolated in query history |
| Build | `dbt build`: 28 models, 1 seed, 334 tests |

## Baseline: where the time goes

One full build, as of the end of Phase 8:

| Measure | Value |
|---|---|
| Wall clock | 27 s |
| Queries | 513, of which 363 `SELECT` (tests) |
| Snowflake execution time | 47.8 s (summed over parallel queries) |
| Snowflake compilation time | 71.8 s |
| Queued for warehouse capacity | 5.0 s |
| Data scanned | 3.1 GB |

Two things stand out:

1. **Compilation took longer than execution.** The data is small, so Snowflake spends
   more time planning queries than running them. A test on a view plans the whole
   stack of views beneath it, back to RAW.
2. **Tests cost twice as much as models** (122 s of dbt time against 56 s), and one
   model accounted for a quarter of all test time:

| Model tested | Materialization | Tests | Test time | Per test |
|---|---|---:|---:|---:|
| `int_orders_enriched` | view | 22 | 31.2 s | 1.4 s |
| `int_customer_orders` | view | 15 | 6.5 s | 0.4 s |
| `fct_orders` | table | 25 | 3.7 s | 0.15 s |

`int_orders_enriched` joins four models over RAW, and as a view every one of its tests
and `fct_orders` recomputed the join. `int_customer_orders` is read by three models and
17 tests and ran its window functions over every order each time.

## Change: two intermediate models become tables

The project rule is "intermediate: views until a model is expensive enough to need a
table" (`dbt_project.yml`). These two met it, so they are now tables. Each build was
run twice to separate the change from run-to-run noise:

| Per full build (Snowflake) | Views, avg of 2 | Tables, avg of 2 | Change |
|---|---:|---:|---:|
| Execution time | 51.3 s | 39.9 s | -22% |
| Compilation time | 89.4 s | 60.8 s | -32% |
| Data scanned | 3,119 MB | 2,181 MB | -30% |
| Queued | 4.1 s | 0 s | gone |
| Wall clock | 30.8 s | 25.6 s | -17% |

Data scanned is the most reliable figure (it was identical across runs); wall clock
varied by several seconds between identical runs. The two tables add 22 MB of storage.

## Materialization review

| Models | Materialization | Decision |
|---|---|---|
| 9 staging models | view | Keep. Thin renames over RAW, and their heavy readers now read the intermediate tables instead |
| 3 `int_order_*_aggregated_to_orders` | view | Keep. Each is read by one model and 7 tests, about 1 s of test time each |
| `int_orders_enriched`, `int_customer_orders` | table | Changed (above) |
| Dimensions, `fct_orders`, `fct_order_status_history` | table | Keep. Read by marts and Power BI |
| `fct_order_items` | incremental | Keep, with the trade-off below |
| 7 marts | table, contract | Keep. Power BI reads them directly |

**No clustering keys.** The largest table, `fct_order_items`, is 15.5 MB. A Snowflake
micro-partition holds 50 to 500 MB of uncompressed data, so every table fits in a few
partitions and there is nothing to prune.

### Incremental `fct_order_items`: the break-even

Timed twice each:

| Run | Time |
|---|---|
| Full refresh (rebuild the table) | 1.9 to 2.5 s |
| Incremental, nothing new to merge | 2.8 s |
| Incremental, every row in the lookback window | 3.6 to 4.5 s |

At 112,649 rows, a full refresh is faster than a merge: a merge has fixed steps
(temporary table, describe, merge) that cost more than rewriting 15 MB. Incremental
pays off once the table is large compared with what changes each day, which is how
the daily feed grows. It is kept because that is the pattern the pipeline needs, and
its correctness is proven (Phase 8: two incremental runs equal a full rebuild).

In development every incremental run currently reprocesses all items: the whole replay
was loaded into RAW within 21 minutes, so a 3-day lookback on load time covers every
order. With one batch a day, the same lookback covers the last three batches.

## Cost

The development role cannot read warehouse metering history, so credits are derived
from Snowflake's billing rules: an X-Small warehouse uses 1 credit per hour, billed per
second while running, with a 60-second minimum each time it resumes. A build keeps the
warehouse running for about 26 s plus up to 60 s before auto-suspend:

- **One full build:** about 0.025 credits.
- **One build a day (the Phase 10 schedule):** about 0.75 credits a month.

At this scale the change above is about speed and feedback time, not money: it saves
roughly 5 s of warehouse time per build. The same pattern (a view stack recomputed by
every test) is what would cost money as the data grows, which is why it is fixed now
and measured rather than assumed.

## Reproducing the measurement

Run `dbt build`, note the start and end time in UTC, then:

```sql
select
    query_type,
    count(*) as queries,
    sum(execution_time) / 1000 as execution_s,
    sum(compilation_time) / 1000 as compilation_s,
    sum(queued_overload_time) / 1000 as queued_s,
    sum(bytes_scanned) / 1e6 as mb_scanned
from table(olist_analytics_dev.information_schema.query_history(result_limit => 10000))
where
    query_tag = 'dbt_olist_dev'
    and execution_status = 'SUCCESS'
    and start_time >= '<start> +0000'::timestamp_tz
    and end_time <= '<end> +0000'::timestamp_tz
group by all
order by execution_s desc;
```

Per-model and per-test timings are in `transform/target/run_results.json`.
