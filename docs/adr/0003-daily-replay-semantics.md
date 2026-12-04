# ADR 0003: Daily replay semantics

- **Status:** Accepted (2026-12-04)
- **Date:** 2026-12-04
- **Builds on:** [ADR 0001](0001-daily-ingestion-and-orchestration.md) (replay and orchestration),
  [ADR 0002](0002-raw-layer-conventions.md) (raw conventions)

## Context

ADR 0001 decided to simulate a daily feed by replaying the static Kaggle snapshot one
business day at a time. This ADR fixes what "the files for day D" contain. The snapshot
only holds each order's **final** state plus a few lifecycle timestamps, so some rules
have to be chosen, not derived. Each choice below is written so it can be explained and
tested.

## Decision

### 1. Window and opening history

| Part | Dates | Content |
|---|---|---|
| Opening history | as of **2018-06-30** | One batch with the state of the business at the end of 2018-06-30, built with the same as-of rules as a daily batch |
| Daily batches | **2018-07-01 to 2018-08-31** (62 days) | One batch per simulated day |

The replay ends on 2018-08-31, the last month with dense data (D11). The 20 orders purchased
after that date are never emitted, and orders whose later events fall after 2018-08-31
stay in the state they had on 2018-08-31. This is by design: the replay stops where the
data stops.

`OLIST_RAW.OLIST` is rebuilt for the replay: the 8 tables are emptied, the opening history
is loaded, then the daily batches. The Phase 2 full load remains reproducible with
`python -m olist_ingest.load` on an empty RAW.

### 2. Order status as of day D

An order exists from its purchase date. Its **events** are the timestamps the snapshot
has: purchase (`created`), approval (`approved`), hand-over to the carrier (`shipped`) and
delivery (`delivered`). As of the end of day D:

1. Timestamps after D are blank. The estimated delivery date is known at purchase, so it
   is always present.
2. Before the order's **last event**, the status is the furthest lifecycle step reached on
   or before D (`created`, `approved`, `shipped` or `delivered`). The furthest step, not the
   most recent one: 261 orders in the window were handed to the carrier before their
   approval (D8), and the most recent event would move them back from `shipped` to
   `approved`.
3. From the day of the last event, the status is the order's **final status** from the
   snapshot.

Rule 3 covers what the snapshot cannot time:

- **`canceled` and `unavailable`** have no timestamp. The order becomes canceled on the day
  of its last recorded event, which for most of them is the purchase day.
- **`invoiced` and `processing`** have no timestamp either. They appear on the day of the
  last event (usually approval) and never progress further, as in the snapshot.
- **The 8 delivered orders without a delivery date (D8)** become `delivered` on the day of
  their last event, with the delivery date still blank, exactly as in the snapshot.

An event timestamp earlier than the purchase (the 166 orders handed to the carrier before
purchase, D8) counts as happening on the purchase day: an order can't change before it
exists. The timestamp itself is emitted unchanged, so the D8 flags still fire in dbt.

### 3. What a batch for day D contains

| Table | Rows in the batch for D | Why |
|---|---|---|
| orders | every order with an event on D, in its as-of-D state | Each status change arrives as a new version of the row (an update) |
| order_items, order_payments | rows of orders purchased on D | Fixed at checkout |
| order_reviews | reviews **answered** on D, or on the order's purchase day if that is later | A review row only exists once the customer answers the survey; emitting it on `review_creation_date` would deliver an answer before it was given. 59 reviews in the snapshot were answered before their order's purchase (mostly canceled orders); a review can't arrive before its order exists, so they wait for it. The 17 whose order is purchased after 2018-08-31 are never emitted |
| customers | customers of orders purchased on D | `customer_id` is created per order (D3) |
| products, sellers | rows first referenced by an item on D | New dimension members appear when first sold |
| category_translation | opening history only | A reference table, not a feed (ADR 0002, R9) |

The opening history contains everything with a date on or before 2018-06-30 under the same
rules: every order purchased by then in its as-of state, their items, payments and
customers, reviews answered by then, and every product and seller referenced by those
items.

### 4. Files and loading

- The replay writes `data/landing/olist/load_date=D/<table>_D.csv` with the source headers
  and CSV format, plus a `_manifest.json` with row counts and SHA-256 per file: the same
  contract as the Kaggle snapshot, so the loader reconciles a batch the same way.
- File names carry the date, so no name is reused (ADR 0002: COPY load history lasts
  64 days). In the stage, a replay file's name also carries the start of its SHA-256:
  staged files are never overwritten, so a regenerated batch with different content gets
  a new name instead of silently loading the old bytes. (Found when a corrected batch was
  reloaded: PUT kept the old staged file and the reconciliation caught 2 extra reviews.)
- `_LOAD_DATE` in RAW is the simulated business date D; `_LOADED_AT` is the real load
  time.
- Replaying a day is deterministic: the same snapshot and date always give byte-identical
  files, so a rerun is skipped by COPY and changes nothing.
- Batches load strictly in business-date order: staging keeps the newest version of each
  row, so a day loaded before the previous one would let older statuses win.
- The next day to load is derived from RAW itself: the first batch whose files are not all
  in RAW with the row counts of its manifest. A partly failed day is retried on the next
  run, an emptied RAW starts again from the opening history, and the scheduled run in
  Phase 10 needs no local state. (`_LOAD_AUDIT` records every attempt, failed ones
  included, so it is the log, not the source of truth.)
- The loader refuses replay batches while RAW still holds the full snapshot load, so the
  two can never mix. `python -m olist_ingest.load --reset-raw --yes` empties the 8 tables
  with TRUNCATE, which also clears COPY's load history.

### 5. dbt on top of the replay

- **Staging** already keeps the latest version per key (`_loaded_at`); with the replay
  that becomes the current state of each order. The deduplication block moves into one
  macro.
- **Order-status history** is built from RAW, not with a dbt snapshot. RAW is append-only,
  so every version of every order is already there with its business date. A snapshot
  would record when dbt happened to run, not when the status changed, would miss changes
  between two runs, and could not be rebuilt if lost. `fct_order_status_history` holds one
  row per order and status with `valid_from` and `valid_to` business dates.
- **`fct_order_items` becomes incremental** (merge on `order_item_id`). Items never change,
  but their order's status does, so each run also reprocesses the items of orders that
  received a new version since the last run (`_loaded_at` with a lookback window).
- **Source freshness** is switched on: RAW must have received a batch recently.

## Validation

- **Replay to the end equals the snapshot.** For every order whose events all fall on or
  before 2018-08-31, the latest replayed version must equal the snapshot row exactly. The
  same holds for items, payments, reviews, customers, products and sellers in scope.
- **Nothing arrives before what it references.** After every batch, every order's
  customer, every item's order, product and seller, and every payment's and review's
  order have already been delivered.
- **Every batch reconciles** with its manifest in `_LOAD_AUDIT`.
- **dbt after the last batch** reproduces the Phase 7 figures for the replay window, apart
  from the orders that are still open on 2018-08-31 by design.

## Consequences

- RAW now holds several versions of each order. Staging and the history model rely on
  `_loaded_at` and `_load_date`, which every row has (ADR 0002, R3).
- Until the replay reaches 2018-08-31, the marts show the business as of the last replayed
  day, which is the point of a daily pipeline.
- Two invented rules (cancellation day, untimed statuses) are simplifications. They are
  documented here and visible in the status history.
