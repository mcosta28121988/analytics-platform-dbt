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
         account: "{{ env_var('SNOWFLAKE_ACCOUNT') }}"
         user: "{{ env_var('SNOWFLAKE_USER') }}"
         authenticator: snowflake_jwt
         private_key_path: "{{ env_var('SNOWFLAKE_PRIVATE_KEY_PATH') }}"
         private_key_passphrase: "{{ env_var('SNOWFLAKE_PRIVATE_KEY_PASSPHRASE') }}"
         role: OLIST_TRANSFORMER_DEV
         warehouse: OLIST_TRANSFORMING_WH
         database: OLIST_ANALYTICS_DEV
         schema: "{{ env_var('DBT_DEV_SCHEMA', 'dbt_mcosta') }}"
         threads: 4
         query_tag: dbt_olist_dev
   ```

2. dbt does not read `.env` itself. Load it into each new PowerShell terminal:

   ```powershell
   cd C:\Users\costa\workspace\enterprise_platform
   . .\scripts\load-env.ps1          # leading dot = keep the variables in this session
   cd transform
   ```

## Everyday commands (PowerShell, in `transform/`)

```powershell
dbt debug                          # connection + profile check
dbt parse; dbt compile             # project resolves
dbt test --select "source:olist"   # source tests (keys, within-file uniqueness, relationships)
```

## Layout

| Path | Contents |
|---|---|
| `models/staging/olist/_olist__sources.yml` | Raw tables declared as sources, with descriptions and tests |
| `models/staging/` | One view per source, typed and renamed (Phase 4) |
| `models/intermediate/` | Reusable joins and aggregations to order grain (Phase 5) |
| `models/marts/` | Dimensions, facts and KPI marts as tables (Phases 6-7) |
| `tests/generic/` | Project generic tests (`unique_combination_of_columns`) |

## Source test design

- **Uniqueness is tested within a file** (`key + _source_file`). Raw is append-only, so once the
  daily replay runs, an order legitimately appears in several files. Cross-file uniqueness is
  tested in staging, after deduplication.
- **No freshness yet.** The data is a one-off historical snapshot; a freshness threshold would
  fail the day after loading and tell us nothing. Freshness on `_loaded_at` arrives with the
  daily replay (Phase 8).
- **Negative control:** `review_id` alone has 789 duplicates (Phase 0, D1). This is why the
  reviews key is `review_id + order_id`.
