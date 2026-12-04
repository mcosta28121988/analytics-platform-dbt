# transform/: dbt project `olist`

Runs on **dbt Fusion** (`dbt --version` → 2.0.x). It reads `OLIST_RAW.OLIST` and builds into
`OLIST_ANALYTICS_DEV.<your schema>` (dev) or `OLIST_ANALYTICS` (prod, Phase 10).

## Setup (once per machine)

1. Add the `olist` profile to `%USERPROFILE%\.dbt\profiles.yml`. It holds **no secrets**:
   every value is an `env_var()` resolved from the repo's `.env`.

   ```yaml
   olist:
     target: dev
     outputs:
       dev:
         type: snowflake
         account: "{{ env_var('DBT_OLIST_ACCOUNT') }}"
         user: "{{ env_var('DBT_OLIST_USER') }}"
         authenticator: snowflake_jwt
         private_key_path: "{{ env_var('DBT_OLIST_PRIVATE_KEY_PATH') }}"
         private_key_passphrase: "{{ env_var('DBT_OLIST_PRIVATE_KEY_PASSPHRASE') }}"
         role: OLIST_TRANSFORMER_DEV
         warehouse: OLIST_TRANSFORMING_WH
         database: OLIST_ANALYTICS_DEV
         schema: "{{ env_var('DBT_OLIST_DEV_SCHEMA') }}"
         threads: 4
         query_tag: dbt_olist_dev
   ```

   The profile reads project-namespaced `DBT_OLIST_*` names, not the generic `SNOWFLAKE_*`
   names in `.env`. That way a user-wide setting (step 3) can never replace the Snowflake
   settings of another project on the same machine.

   Every developer builds into their own schema in `OLIST_ANALYTICS_DEV`, named by
   `DBT_OLIST_DEV_SCHEMA` in `.env` (e.g. `dbt_jsmith`). The profile has no default on
   purpose: if the variable is missing, dbt stops with an error instead of building
   into another developer's schema.

2. dbt does not read `.env` itself. Load it into each new PowerShell terminal (this also
   sets the `DBT_OLIST_*` names from the `SNOWFLAKE_*` values):

   ```powershell
   cd C:\Users\costa\workspace\enterprise_platform
   . .\scripts\load-env.ps1          # leading dot = keep the variables in this session
   cd transform
   ```

3. **dbt VS Code extension:** it starts with VS Code, not from a terminal, so it never sees
   variables loaded by step 2. Store the `DBT_OLIST_*` names in the Windows user environment
   once, then restart VS Code completely:

   ```powershell
   .\scripts\set-user-env.ps1            # rerun after changing .env; -Remove to undo
   ```

## Everyday commands (PowerShell, in `transform/`)

```powershell
dbt debug                          # connection + profile check
dbt parse; dbt compile             # project resolves
dbt test --select "source:olist"   # source tests (keys, within-file uniqueness, relationships)
dbt build                          # every model and test, in dependency order
dbt source freshness               # has RAW received a batch recently?
dbt docs generate; dbt docs serve  # docs site with lineage, on http://127.0.0.1:8580
```

Reconciliation tests keep their failing rows in `<schema>_test_failures`
(docs/data_quality.md).

## Layout

| Path | Contents |
|---|---|
| `models/staging/olist/_olist__sources.yml` | Raw tables declared as sources, with descriptions and tests |
| `models/staging/` | One view per source, typed and renamed (Phase 4) |
| `models/intermediate/` | Reusable joins and aggregations to order grain (Phase 5) |
| `models/marts/` | Dimensions, facts and KPI marts as tables (Phases 6-7) |
| `tests/generic/` | Project generic tests (`unique_combination_of_columns`, `accepted_range`, `expression_is_true`) |
| `tests/reconciliation/` | Singular tests that reconcile each layer with the one below it |
| `models/overview.md` | Landing page of the dbt docs site |

## Conventions

The project follows dbt Labs' published best practices: *How we structure our dbt
projects* and *How we style our dbt models / SQL*. SQL style is enforced by SQLFluff
(`transform/.sqlfluff`) through pre-commit, so it is checked on every commit.

```powershell
sqlfluff lint models tests           # in transform/, with the repo .venv active
pre-commit run --all-files           # everything pre-commit checks (repo root)
```

**Naming**

| Layer | Model name | YAML |
|---|---|---|
| staging | `stg_<source>__<entity>` (plural), e.g. `stg_olist__orders` | `_<source>__sources.yml`, `_<source>__models.yml` |
| intermediate | `int_<entity>_<verb>`, e.g. `int_order_items_aggregated` | `_int__models.yml` |
| marts | `fct_<process>`, `dim_<entity>`, `mart_<topic>` | `_<area>__models.yml` |

**Columns**
- Primary key `<object>_id`, string type; the same name everywhere (`customer_id`, never `id`).
- Booleans start with `is_` / `has_`; timestamps end in `_at`, dates in `_date`, past tense (`purchased_at`).
- Money in decimal currency (BRL), `number(10,2)`; zip prefixes stay strings (D4).
- Business terms, not source terms, and no abbreviations. Source typos are fixed in staging (D12).
- Column order inside a model: ids, strings, numerics, booleans, dates, timestamps, load metadata.

**SQL**
- Lowercase, 4-space indent, trailing commas, lines ≤ 80 characters, explicit `as`.
- Import CTEs (`source()` / `ref()`) at the top, then one CTE per logical step, ending in `select * from <final_cte>`.
- Explicit join types (`inner join`, `left join`), columns prefixed with the CTE name in joins, `union all` unless deduplication is intended.
- Aggregate child tables to the parent grain before joining (D2).

**Deliberate deviations from the dbt guides**

| Guide says | This project | Why |
|---|---|---|
| Timestamps in UTC | Kept in Brazil local time, `timestamp_ntz` | The source has no time zone, and Brazil spans several zones, so a conversion would be a guess. Documented on each column. |
| SQLFluff `templater = dbt` | `templater = jinja` with dbt builtins | The dbt templater needs dbt-core in Python; this project runs dbt Fusion. Style rules don't need compiled SQL. |
| SQLFluff rule ST06 (plain columns before calculated ones) | Disabled | It conflicts with the guide's column order by type. |

## Source test design

- **Uniqueness is tested within a file** (`key + _source_file`). Raw is append-only, so once the
  daily replay runs, an order legitimately appears in several files. Cross-file uniqueness is
  tested in staging, after deduplication.
- **No freshness yet.** The data is a one-off historical snapshot; a freshness threshold would
  fail the day after loading and tell us nothing. Freshness on `_loaded_at` arrives with the
  daily replay (Phase 8).
- **Negative control:** `review_id` alone has 789 duplicates (Phase 0, D1). This is why the
  reviews key is `review_id + order_id`.
