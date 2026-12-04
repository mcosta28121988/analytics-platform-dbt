# Olist Analytics Platform

An end-to-end analytics engineering project on the
[Olist Brazilian E-Commerce dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)
(~100k orders, 2016–2018). It's built like a production platform: immutable raw data,
layered dbt models with explicit grain, data-quality tests, CI, a BI layer that
reconciles with the warehouse and, later, a read-only AI analyst.

> **Status:** Phase 9: the warehouse is fed by a simulated daily replay; staging, star schema and 7 business marts are built, with 334 tests, enforced contracts on the marts and measured build performance. See [docs/PROJECT_STATUS.md](docs/PROJECT_STATUS.md).

## Architecture

```mermaid
flowchart LR
    K[Kaggle API] -->|download snapshot| L[data/raw<br/>immutable snapshot]
    L -->|daily replay| S[(Snowflake stage)]
    S -->|COPY INTO| R[(RAW<br/>append-only)]
    R --> STG[dbt staging]
    STG --> INT[dbt intermediate]
    INT --> M[dbt marts<br/>dims · facts · KPIs]
    M --> BI[Power BI]
    M -.->|read-only, allowlisted| AI[AI analyst - future]
    GH[GitHub Actions<br/>daily schedule + CI] -.orchestrates.-> S
    GH -.-> STG
```

Raw-layer rules (all VARCHAR, load metadata, audit table) are in [ADR 0002](docs/adr/0002-raw-layer-conventions.md).
The daily-ingestion and orchestration design is in
[ADR 0001](docs/adr/0001-daily-ingestion-and-orchestration.md).

### The daily feed is simulated

Olist is a static historical snapshot. To run the platform like a live business, a replay
job ([ADR 0003](docs/adr/0003-daily-replay-semantics.md)) plays the history forward one
business day per run: the state of the business as of 2018-06-30 is loaded once, then
every day from 2018-07-01 to 2018-08-31 arrives as its own batch, with new orders,
status changes on older ones, and late-arriving reviews. Replaying to the end reproduces
the snapshot exactly, which is validated in code.

### Data quality and documentation

Every model has a primary-key test and documented columns, enforced in pre-commit.
Reconciliation tests compare each layer with the one below it, so a lost or duplicated
row stops the build before it reaches a mart; a deliberately injected fanout is caught
this way in [docs/data_quality.md](docs/data_quality.md). Build cost and the
materialization choices are measured in [docs/performance.md](docs/performance.md).

![Lineage of fct_orders in the dbt docs site](docs/images/dbt_lineage_fct_orders.png)

## Repository layout

```
enterprise_platform/
├── ingestion/olist_ingest/   # Python: download, profiling, daily replay, Snowflake load
├── data/                     # local only, gitignored
├── docs/                     # inventory, ADRs, findings, status
├── infra/snowflake/          # database, roles, warehouse SQL (run by an admin)
├── transform/                # dbt project (see transform/README.md)
├── scripts/                  # dev helpers (load-env.ps1)
├── bi/                       # (Phase 11) Power BI .pbip project
└── .github/workflows/        # (Phase 10) CI + daily pipeline
```

Folders marked with a phase are created when that phase starts.

## Quickstart (Windows, PowerShell)

```powershell
cd C:\Users\costa\workspace\enterprise_platform
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -e ".[dev]"

Copy-Item .env.example .env        # then paste your Kaggle token into .env
python -m olist_ingest.download    # -> data/raw/olist/snapshot_date=YYYY-MM-DD/
python -m olist_ingest.profiling   # -> docs/data_inventory.md

# Snowflake (after infra/snowflake 01-06 and the SNOWFLAKE_* values in .env)
python -m olist_ingest.snowflake_conn   # connection + privilege smoke test
python -m olist_ingest.load            # Phase 2 full load: PUT + COPY INTO OLIST_RAW.OLIST, reconciled

# Simulated daily feed (ADR 0003): replaces the full load in RAW
python -m olist_ingest.replay --validate        # replay in memory and compare with the snapshot
python -m olist_ingest.load --reset-raw --yes   # empty RAW once, before the first replay load
python -m olist_ingest.load --next              # the next business day (what the daily run does)

# dbt (profile setup: transform/README.md)
. .\scripts\load-env.ps1             # load .env into this terminal
cd transform; dbt debug; dbt build; dbt source freshness
```

## Conventions

- **Snapshots are immutable.** New data means a new dated folder, never an edited one.
- **One source registry** ([config.py](ingestion/olist_ingest/config.py)) drives profiling,
  loading and replay.
- **Secrets** live in `.env` (gitignored) and, later, in GitHub Secrets. Nothing secret is committed.
- **Every fact table and mart states its grain** in its YAML documentation.
- **Data-quality issues are documented, never silently dropped.**

## Dataset attribution

Data: *Brazilian E-Commerce Public Dataset by Olist*, published on Kaggle by Olist.
License listed on the dataset page: CC BY-NC-SA 4.0 (verify on the page before publishing).
The raw data is **not** redistributed in this repository; it is downloaded with the
Kaggle API.
