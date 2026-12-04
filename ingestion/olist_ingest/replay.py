"""Replay the Olist snapshot as a daily feed (ADR 0003).

    python -m olist_ingest.replay --opening            # opening history as of 2018-06-30
    python -m olist_ingest.replay --date 2018-07-01    # the batch for one simulated day
    python -m olist_ingest.replay --through 2018-07-10 # every batch up to a day (skips existing)
    python -m olist_ingest.replay --validate           # replay to the end in memory, compare

A batch is written to data/landing/olist/load_date=D/ as <table>_D.csv files with the
source headers, plus a _manifest.json (row count and SHA-256 per file), the same contract
as the Kaggle snapshot. The replay is deterministic: the same snapshot and day always give
byte-identical files.

Rules (ADR 0003):
- An order exists from its purchase day. Its events are purchase (created), approval
  (approved), hand-over to the carrier (shipped) and delivery (delivered). An event before
  the purchase counts on the purchase day.
- As of day D, timestamps after D are blank. Before the order's last event the status is
  the furthest lifecycle step reached so far; from the last event on, it is the final
  status from the snapshot (this times canceled, unavailable, invoiced and processing).
- The batch for D holds: orders with an event on D (as of D); items, payments and customers
  of orders purchased on D; reviews answered on D (or on the order's purchase day, if the
  answer is earlier); products and sellers first sold on D.
"""

import argparse
import csv
import json
import sys
from dataclasses import dataclass
from datetime import date, timedelta
from pathlib import Path

from olist_ingest.config import DATA_DIR, SOURCES, latest_snapshot_dir
from olist_ingest.download import count_csv_rows, sha256

OPENING_DATE = date(2018, 6, 30)
FIRST_DAY = date(2018, 7, 1)
LAST_DAY = date(2018, 8, 31)
LANDING_DIR = DATA_DIR / "landing" / "olist"

# Order events in lifecycle order: (timestamp column, status the event sets)
EVENTS = [
    ("order_purchase_timestamp", "created"),
    ("order_approved_at", "approved"),
    ("order_delivered_carrier_date", "shipped"),
    ("order_delivered_customer_date", "delivered"),
]
EVENT_TIMESTAMPS = [column for column, _ in EVENTS[1:]]


def day_of(timestamp: str) -> date | None:
    """'2017-10-02 10:56:33' -> date(2017, 10, 2); empty -> None."""
    return date.fromisoformat(timestamp[:10]) if timestamp else None


# ---- Snapshot ---------------------------------------------------------------------------

@dataclass
class Table:
    name: str
    header: list[str]
    rows: list[dict[str, str]]


def read_table(path: Path, name: str) -> Table:
    with open(path, encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        return Table(name, list(reader.fieldnames), list(reader))


@dataclass
class Order:
    row: dict[str, str]
    purchase_day: date
    event_days: list[tuple[date, int]]  # (day, position in EVENTS), clamped to purchase day
    last_event_day: date


class Snapshot:
    """The Kaggle snapshot, indexed for as-of lookups."""

    def __init__(self, snapshot_dir: Path):
        self.tables = {
            s.table: read_table(snapshot_dir / s.filename, s.table)
            for s in SOURCES if s.in_scope
        }
        self.orders = {}
        for row in self.tables["orders"].rows:
            purchase_day = day_of(row["order_purchase_timestamp"])
            event_days = [
                (max(day_of(row[column]), purchase_day), position)
                for position, (column, _) in enumerate(EVENTS)
                if row[column]
            ]
            self.orders[row["order_id"]] = Order(
                row, purchase_day, event_days, max(day for day, _ in event_days)
            )

        # first day each product and seller is sold: the earliest purchase of its items
        self.product_first_day: dict[str, date] = {}
        self.seller_first_day: dict[str, date] = {}
        for item in self.tables["order_items"].rows:
            day = self.orders[item["order_id"]].purchase_day
            for key, first in ((item["product_id"], self.product_first_day),
                               (item["seller_id"], self.seller_first_day)):
                if key not in first or day < first[key]:
                    first[key] = day

        self.customer_purchase_day = {
            o.row["customer_id"]: o.purchase_day for o in self.orders.values()
        }

        # a review arrives when it is answered, but never before its order exists: 59
        # reviews in the snapshot were answered before their order's purchase
        self.review_day: dict[tuple[str, str], date] = {}
        for review in self.tables["order_reviews"].rows:
            answered = day_of(review["review_answer_timestamp"])
            order = self.orders.get(review["order_id"])
            if answered and order:
                self.review_day[(review["review_id"], review["order_id"])] = max(
                    answered, order.purchase_day
                )

    def order_as_of(self, order: Order, as_of: date) -> dict[str, str]:
        """The order row as it looked at the end of day `as_of` (ADR 0003, section 2)."""
        row = dict(order.row)
        for column in EVENT_TIMESTAMPS:
            if row[column] and day_of(row[column]) > as_of:
                row[column] = ""
        if as_of < order.last_event_day:
            # the furthest lifecycle step reached so far: an order handed to the carrier is
            # shipped even when its approval timestamp is later (D8)
            position = max(p for d, p in order.event_days if d <= as_of)
            row["order_status"] = EVENTS[position][1]
        return row


# ---- Batches ------------------------------------------------------------------------------

def build_batch(snap: Snapshot, day: date, opening: bool) -> dict[str, list[dict[str, str]]]:
    """Rows per table for the batch of `day`. Opening = everything on or before `day`."""
    def due(d: date | None) -> bool:
        return d is not None and (d <= day if opening else d == day)

    orders = [
        snap.order_as_of(o, day) for o in snap.orders.values()
        if (o.purchase_day <= day if opening else any(d == day for d, _ in o.event_days))
    ]
    purchased = {o.row["order_id"] for o in snap.orders.values() if due(o.purchase_day)}
    t = snap.tables
    batch = {
        "orders": orders,
        "order_items": [r for r in t["order_items"].rows if r["order_id"] in purchased],
        "order_payments": [r for r in t["order_payments"].rows if r["order_id"] in purchased],
        "customers": [r for r in t["customers"].rows
                      if due(snap.customer_purchase_day.get(r["customer_id"]))],
        "products": [r for r in t["products"].rows
                     if due(snap.product_first_day.get(r["product_id"]))],
        "sellers": [r for r in t["sellers"].rows
                    if due(snap.seller_first_day.get(r["seller_id"]))],
        "order_reviews": [r for r in t["order_reviews"].rows
                          if due(snap.review_day.get((r["review_id"], r["order_id"])))],
    }
    if opening:
        batch["category_translation"] = list(t["category_translation"].rows)
    return batch


def write_batch(snap: Snapshot, day: date, opening: bool) -> Path:
    """Write the batch files and manifest. Existing batches are never overwritten."""
    batch_dir = LANDING_DIR / f"load_date={day.isoformat()}"
    if (batch_dir / "_manifest.json").exists():
        return batch_dir
    batch_dir.mkdir(parents=True, exist_ok=True)
    files = []
    for table, rows in build_batch(snap, day, opening).items():
        path = batch_dir / f"{table}_{day.isoformat()}.csv"
        header = snap.tables[table].header
        with open(path, "w", encoding="utf-8", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=header, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
        files.append({"table": table, "filename": path.name, "bytes": path.stat().st_size,
                      "sha256": sha256(path), "row_count": count_csv_rows(path)})
    manifest = {"kind": "opening" if opening else "daily", "business_date": day.isoformat(),
                "snapshot": latest_snapshot_dir().name, "files": files}
    (batch_dir / "_manifest.json").write_text(json.dumps(manifest, indent=2))
    return batch_dir


def replay_days(through: date) -> list[date]:
    days, d = [], FIRST_DAY
    while d <= through:
        days.append(d)
        d += timedelta(days=1)
    return days


# ---- Validation -----------------------------------------------------------------------------

KEYS = {s.table: s.expected_key for s in SOURCES if s.in_scope}
KEYS["order_reviews"] = ["review_id", "order_id"]  # D1: review_id alone is not unique


def validate(snap: Snapshot) -> int:
    """Replay every batch in memory and compare the latest version of each row with the
    snapshot (ADR 0003, Validation). Returns the number of failed checks."""
    latest: dict[str, dict[tuple, dict]] = {t: {} for t in KEYS}
    deliveries: dict[str, dict[tuple, int]] = {t: {} for t in KEYS}
    history: dict[str, list[str]] = {}  # order_id -> status of each delivered version
    # (table, column) -> (referenced table, column): what must already be delivered
    references = {
        ("orders", "customer_id"): ("customers", "customer_id"),
        ("order_items", "order_id"): ("orders", "order_id"),
        ("order_items", "product_id"): ("products", "product_id"),
        ("order_items", "seller_id"): ("sellers", "seller_id"),
        ("order_payments", "order_id"): ("orders", "order_id"),
        ("order_reviews", "order_id"): ("orders", "order_id"),
    }
    delivered: dict[tuple[str, str], set[str]] = {ref: set() for ref in references.values()}
    orphans: dict[tuple[str, str], int] = dict.fromkeys(references, 0)
    schedule = [(OPENING_DATE, True)] + [(d, False) for d in replay_days(LAST_DAY)]
    for day, opening in schedule:
        batch = build_batch(snap, day, opening)
        # a batch may reference rows from earlier batches or from itself, never later ones
        for (ref_table, ref_column), keys in delivered.items():
            keys.update(r[ref_column] for r in batch.get(ref_table, []))
        for (table, column), ref in references.items():
            orphans[(table, column)] += sum(
                r[column] not in delivered[ref] for r in batch.get(table, [])
            )
        for table, rows in batch.items():
            for row in rows:
                key = tuple(row[c] for c in KEYS[table])
                latest[table][key] = row
                deliveries[table][key] = deliveries[table].get(key, 0) + 1
                if table == "orders":
                    history.setdefault(row["order_id"], []).append(row["order_status"])

    failures = 0

    def check(name: str, ok: bool, detail: str) -> None:
        nonlocal failures
        failures += not ok
        print(f"  [{'PASS' if ok else 'FAIL'}] {name}: {detail}")

    print("Replay validation: opening history + "
          f"{len(schedule) - 1} daily batches ({FIRST_DAY} to {LAST_DAY})")

    # orders: closed by the end of the replay -> identical to the snapshot
    closed = [o for o in snap.orders.values() if o.last_event_day <= LAST_DAY]
    still_open = [o for o in snap.orders.values()
                  if o.purchase_day <= LAST_DAY < o.last_event_day]
    not_purchased = [o for o in snap.orders.values() if o.purchase_day > LAST_DAY]
    wrong = [o.row["order_id"] for o in closed
             if latest["orders"].get((o.row["order_id"],)) != o.row]
    check("orders closed by the end equal the snapshot", not wrong,
          f"{len(closed):,} orders, {len(wrong)} differ")
    open_ok = all(
        latest["orders"].get((o.row["order_id"],)) == snap.order_as_of(o, LAST_DAY)
        for o in still_open
    )
    check("orders still open on the last day keep their last-day state", open_ok,
          f"{len(still_open):,} orders")
    check("orders purchased after the last day are never emitted",
          len(latest["orders"]) == len(snap.orders) - len(not_purchased),
          f"{len(not_purchased)} orders")

    # every other table: each row arrives once, unchanged, if it is due by the last day
    for table, key_columns in KEYS.items():
        if table == "orders":
            continue
        snap_rows = {tuple(r[c] for c in key_columns): r for r in snap.tables[table].rows}
        repeated = sum(n > 1 for n in deliveries[table].values())
        changed = sum(snap_rows[k] != r for k, r in latest[table].items())
        check(f"{table} delivered once and unchanged", repeated == 0 and changed == 0,
              f"{len(latest[table]):,} of {len(snap_rows):,} rows delivered, "
              f"{repeated} repeated, {changed} changed")

    # references: nothing points to a row that has not arrived yet
    for (table, column), count in orphans.items():
        ref_table, _ = references[(table, column)]
        check(f"{table}.{column} only references delivered {ref_table}", count == 0,
              f"{count} orphan rows")

    # status never goes backwards: event statuses only move forward in the lifecycle, and
    # a final status without a timestamp (canceled, invoiced...) only on the last version
    rank = {status: i for i, (_, status) in enumerate(EVENTS)}
    backwards = 0
    for versions in history.values():
        ranks = [rank.get(status) for status in versions]
        event_ranks = [r for r in ranks if r is not None]
        if None in ranks[:-1] or event_ranks != sorted(event_ranks):
            backwards += 1
    check("order status never goes backwards", backwards == 0,
          f"{sum(len(v) for v in history.values()):,} versions of {len(history):,} orders, "
          f"{backwards} out of order")

    # determinism: building the same batch twice gives the same rows
    check("batches are deterministic",
          build_batch(snap, FIRST_DAY, False) == build_batch(snap, FIRST_DAY, False),
          f"batch {FIRST_DAY} rebuilt and compared")
    return failures


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--opening", action="store_true", help=f"history as of {OPENING_DATE}")
    group.add_argument("--date", type=date.fromisoformat, help="one simulated day")
    group.add_argument("--through", type=date.fromisoformat, help="every day up to this one")
    group.add_argument("--validate", action="store_true", help="replay in memory and compare")
    args = parser.parse_args()

    snap = Snapshot(latest_snapshot_dir())
    if args.validate:
        failures = validate(snap)
        print("All checks passed." if not failures else f"{failures} check(s) failed.")
        return 1 if failures else 0

    if args.opening:
        days, opening = [OPENING_DATE], True
    else:
        last = args.date or args.through
        if not FIRST_DAY <= last <= LAST_DAY:
            parser.error(f"replay days run from {FIRST_DAY} to {LAST_DAY}")
        days, opening = ([args.date] if args.date else replay_days(args.through)), False

    for day in days:
        batch_dir = write_batch(snap, day, opening)
        manifest = json.loads((batch_dir / "_manifest.json").read_text())
        counts = ", ".join(f"{f['table']} {f['row_count']:,}" for f in manifest["files"])
        print(f"{day} -> {batch_dir.relative_to(DATA_DIR.parent)}: {counts}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
