"""Load Olist files into OLIST_RAW.OLIST through an internal stage (PUT + COPY INTO).

    python -m olist_ingest.load                          # latest snapshot, all in-scope files
    python -m olist_ingest.load --only orders,sellers    # a subset of tables

Daily replay batches (ADR 0003), from data/landing/olist/load_date=D/:

    python -m olist_ingest.load --next                   # the next business day (generated if needed)
    python -m olist_ingest.load --through 2018-07-10     # every missing day up to this one
    python -m olist_ingest.load --reset-raw --yes        # empty the 8 raw tables (rebuild)

Batches load strictly in business-date order: staging keeps the newest version of each
row, so a day loaded before the previous one would let older order statuses win. A day
counts as loaded only when every file in its manifest is in RAW with the expected row
count, so the next day is always derived from RAW itself: a partly failed day is retried,
and an emptied RAW starts again from the opening history.

Design (ADR 0001, ADR 0002):
- RAW is as delivered: every source column is VARCHAR, no business logic. Typing and
  cleaning happen in dbt staging, where they are tested and documented.
- Append-only, with load metadata on every row: _source_file, _file_row_number, _load_id,
  _load_date, _loaded_at. This traces any raw row back to the exact file and run that
  delivered it.
- Idempotent: COPY INTO remembers which staged files it already loaded into each table,
  so a rerun skips them instead of duplicating rows.
- Fail loudly: the CSV header is checked against the table before loading (COPY maps
  columns by position), and ON_ERROR = ABORT_STATEMENT rejects a bad file as a whole.
- Reconciled: rows in RAW per file are compared with the manifest row counts from Phase 0,
  written to OLIST_RAW.OLIST._LOAD_AUDIT and to docs/phase2_load_reconciliation.md.
  The exit code is 1 if anything does not reconcile.

The loader owns its objects (file format, stage, raw tables, audit table) and creates them
idempotently. Account-level objects (roles, warehouses, databases) stay in infra/snowflake,
run by admins. That mirrors a common split: the platform team provisions, the pipeline
manages what it writes.
"""

import argparse
import csv
import json
import re
import shutil
import sys
import tempfile
import uuid
from dataclasses import dataclass
from datetime import UTC, date, datetime
from pathlib import Path

from olist_ingest import replay
from olist_ingest.config import DOCS_DIR, SOURCES, SourceFile, latest_snapshot_dir
from olist_ingest.snowflake_conn import connect

ROLE = "OLIST_LOADER"
WAREHOUSE = "OLIST_LOADING_WH"
SCHEMA = "OLIST_RAW.OLIST"
STAGE = f"{SCHEMA}.OLIST_LANDING"
FILE_FORMAT = f"{SCHEMA}.OLIST_CSV"
AUDIT_TABLE = f"{SCHEMA}._LOAD_AUDIT"
REPORT_PATH = DOCS_DIR / "phase2_load_reconciliation.md"

METADATA_COLUMNS = ["_SOURCE_FILE", "_FILE_ROW_NUMBER", "_LOAD_ID", "_LOAD_DATE", "_LOADED_AT"]
IDENTIFIER = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

SETUP_SQL = [
    f"""create file format if not exists {FILE_FORMAT}
        type = csv
        skip_header = 1
        field_optionally_enclosed_by = '"'   -- review comments contain commas and line breaks
        empty_field_as_null = true           -- an empty field is a missing value
        skip_byte_order_mark = true          -- the translation file starts with a UTF-8 BOM
        encoding = 'UTF8'
        error_on_column_count_mismatch = true
        comment = 'Olist source CSVs, read as delivered'""",
    f"""create stage if not exists {STAGE}
        file_format = {FILE_FORMAT}
        comment = 'Landing zone for Olist files, partitioned by load_date='""",
    f"""create table if not exists {AUDIT_TABLE} (
        load_id          varchar   not null,
        load_date        date      not null,
        table_name       varchar   not null,
        source_file      varchar   not null,
        file_sha256      varchar,
        expected_rows    number,
        rows_loaded      number,   -- rows this run's COPY inserted (0 when skipped)
        rows_in_raw      number,   -- rows in the raw table that came from this file
        status           varchar   not null,
        started_at       timestamp_ntz,
        finished_at      timestamp_ntz,
        message          varchar
    ) comment = 'One row per file per load run: expected vs loaded row counts'""",
]


def read_header(path) -> list[str]:
    with open(path, encoding="utf-8-sig", newline="") as f:
        header = next(csv.reader(f))
    bad = [c for c in header if not IDENTIFIER.match(c)]
    if bad:
        raise ValueError(f"{path.name}: column names are not plain identifiers: {bad}")
    return [c.upper() for c in header]


def table_columns(cur, table: str) -> list[str]:
    cur.execute(
        "select column_name from olist_raw.information_schema.columns "
        "where table_schema = 'OLIST' and table_name = %s order by ordinal_position",
        (table.upper(),),
    )
    return [r[0] for r in cur.fetchall()]


def ensure_table(cur, src: SourceFile, header: list[str]) -> None:
    """Create the raw table, or verify an existing one still matches the file header."""
    table = f"{SCHEMA}.{src.table.upper()}"
    existing = table_columns(cur, src.table)
    expected = header + METADATA_COLUMNS
    if not existing:
        cols = ",\n    ".join(f"{c} varchar" for c in header)
        cur.execute(
            f"""create table {table} (
    {cols},
    _source_file      varchar        not null,
    _file_row_number  number         not null,
    _load_id          varchar        not null,
    _load_date        date           not null,
    _loaded_at        timestamp_ntz  not null
) comment = '{src.description.replace("'", "''")} (raw, as delivered)'"""
        )
    elif existing != expected:
        raise RuntimeError(
            f"Schema drift in {table}: file columns {header} do not match the table "
            f"{existing[: -len(METADATA_COLUMNS)]}. Stop and review before loading."
        )


def copy_file(cur, src: SourceFile, header: list[str], stage_dir: str, staged_name: str,
              load_id: str, load_date: str) -> int:
    """COPY one staged file into its raw table. Returns rows loaded (0 if already loaded)."""
    positions = ", ".join(f"${i}" for i in range(1, len(header) + 1))
    columns = ", ".join(header + METADATA_COLUMNS)
    cur.execute(
        f"""copy into {SCHEMA}.{src.table.upper()} ({columns})
from (
    select {positions},
           metadata$filename, metadata$file_row_number,
           %s, %s::date, sysdate()
    from @{STAGE}/{stage_dir}/
)
files = ('{staged_name}')
file_format = (format_name = '{FILE_FORMAT}')
on_error = abort_statement""",
        (load_id, load_date),
    )
    desc = [d[0].lower() for d in cur.description]
    rows = [dict(zip(desc, r)) for r in cur.fetchall()]
    # A skipped (already loaded) file returns a single status row without rows_loaded.
    return sum(int(r.get("rows_loaded") or 0) for r in rows)


def rows_in_raw(cur, table: str, source_file: str) -> int:
    cur.execute(f"select count(*) from {SCHEMA}.{table.upper()} where _source_file = %s",
                (source_file,))
    return cur.fetchone()[0]


def write_report(results: list[dict], load_id: str, snapshot: str) -> None:
    lines = [
        "# Phase 2 load reconciliation",
        "",
        f"_Generated by `python -m olist_ingest.load`. Run `{load_id}`, snapshot `{snapshot}`._",
        "",
        ("Expected rows come from the Phase 0 manifest (parsed with a real CSV reader, so "
         "multi-line review comments count once). `rows_in_raw` counts every row in RAW that "
         "came from the file, across all runs, so a rerun must not change it."),
        "",
        "| Table | Source file | Expected | Loaded this run | In RAW | Status |",
        "|---|---|---:|---:|---:|---|",
    ]
    for r in results:
        lines.append(
            f"| {r['table_name']} | {r['source_file']} | {r['expected_rows']:,} | "
            f"{r['rows_loaded']:,} | {r['rows_in_raw']:,} | {r['status']} |"
        )
    total_ok = sum(r["status"] in ("LOADED", "ALREADY_LOADED") for r in results)
    lines += ["", f"**{total_ok} / {len(results)} files reconcile.**", ""]
    REPORT_PATH.write_text("\n".join(lines), encoding="utf-8")


@dataclass
class FileJob:
    """One file to load: where it is, where it is staged, and what RAW must hold after."""
    src: SourceFile
    path: Path
    stage_dir: str
    expected_rows: int
    sha256: str
    content_addressed: bool = False

    @property
    def staged_name(self) -> str:
        """Name in the stage. Staged files are never overwritten, so a replay batch that
        is regenerated with different content must not reuse a name: replay files carry
        the start of their SHA-256, and COPY can only ever load the bytes in the manifest."""
        if self.content_addressed:
            return f"{self.path.stem}_{self.sha256[:12]}{self.path.suffix}.gz"
        return self.path.name + ".gz"

    @property
    def source_file(self) -> str:
        return f"{self.stage_dir}/{self.staged_name}"


SOURCES_BY_TABLE = {s.table: s for s in SOURCES if s.in_scope}


def snapshot_jobs(only: set[str] | None) -> tuple[str, list[FileJob]]:
    """The Phase 2 full load: every in-scope file of the latest Kaggle snapshot."""
    snapshot_dir = latest_snapshot_dir()
    load_date = snapshot_dir.name.split("=", 1)[1]
    manifest = {f["filename"]: f for f in
                json.loads((snapshot_dir / "_manifest.json").read_text())["files"]}
    jobs = [
        FileJob(s, snapshot_dir / s.filename, f"load_date={load_date}",
                manifest[s.filename]["row_count"], manifest[s.filename]["sha256"])
        for s in SOURCES_BY_TABLE.values() if only is None or s.table in only
    ]
    return load_date, jobs


def batch_jobs(day: date) -> list[FileJob]:
    """The files of one replay batch, from its manifest (ADR 0003)."""
    batch_dir = replay.LANDING_DIR / f"load_date={day.isoformat()}"
    manifest = json.loads((batch_dir / "_manifest.json").read_text())
    return [
        FileJob(SOURCES_BY_TABLE[f["table"]], batch_dir / f["filename"],
                f"load_date={day.isoformat()}", f["row_count"], f["sha256"],
                content_addressed=True)
        for f in manifest["files"]
    ]


def replay_schedule() -> list[tuple[date, bool]]:
    """Every replay batch in load order: (business date, is the opening history)."""
    return [(replay.OPENING_DATE, True)] + [
        (d, False) for d in replay.replay_days(replay.LAST_DAY)
    ]


def loaded_rows_by_file(cur) -> dict[str, int]:
    """Rows in RAW per staged file of the replay, across all 8 tables."""
    union = "\n    union all\n    ".join(
        f"select _source_file from {SCHEMA}.{s.table.upper()} "
        f"where _load_date between %(first)s and %(last)s"
        for s in SOURCES_BY_TABLE.values()
    )
    cur.execute(
        f"select _source_file, count(*) from (\n    {union}\n) group by 1",
        {"first": replay.OPENING_DATE, "last": replay.LAST_DAY},
    )
    return dict(cur.fetchall())


def batch_is_loaded(day: date, loaded: dict[str, int]) -> bool:
    batch_dir = replay.LANDING_DIR / f"load_date={day.isoformat()}"
    if not (batch_dir / "_manifest.json").exists():
        return False
    return all(loaded.get(job.source_file, 0) == job.expected_rows for job in batch_jobs(day))


def next_batch(cur) -> tuple[date, bool] | None:
    """The first replay batch that is not fully in RAW, or None when the replay is done."""
    loaded = loaded_rows_by_file(cur)
    for day, opening in replay_schedule():
        if not batch_is_loaded(day, loaded):
            return day, opening
    return None


def load_files(cur, jobs: list[FileJob], load_id: str, load_date: str) -> list[dict]:
    """PUT + COPY each file, reconcile it with RAW and record it in the audit table."""
    results = []
    for job in jobs:
        src = job.src
        started = datetime.now(UTC).replace(tzinfo=None)
        result = {
            "load_id": load_id, "load_date": load_date, "table_name": src.table.upper(),
            "source_file": job.source_file, "file_sha256": job.sha256,
            "expected_rows": job.expected_rows, "rows_loaded": 0, "rows_in_raw": 0,
            "started_at": started, "message": None,
        }
        try:
            header = read_header(job.path)
            ensure_table(cur, src, header)
            # OVERWRITE = FALSE: a staged file is immutable once landed. PUT keeps the
            # local file name, so a content-addressed file is uploaded from a copy that
            # already carries its staged name.
            with tempfile.TemporaryDirectory() as tmp:
                upload = job.path
                if job.content_addressed:
                    upload = Path(tmp) / job.staged_name.removesuffix(".gz")
                    shutil.copyfile(job.path, upload)
                cur.execute(f"put 'file://{upload.as_posix()}' @{STAGE}/{job.stage_dir}/ "
                            "auto_compress = true overwrite = false")
            result["rows_loaded"] = copy_file(cur, src, header, job.stage_dir,
                                              job.staged_name, load_id, load_date)
            result["rows_in_raw"] = rows_in_raw(cur, src.table, job.source_file)
            if result["rows_in_raw"] != job.expected_rows:
                result["status"] = "MISMATCH"
            elif result["rows_loaded"] == 0:
                result["status"] = "ALREADY_LOADED"
            else:
                result["status"] = "LOADED"
        # Record any failure in the audit table, keep going, and fail the run at the end.
        except Exception as e:  # noqa: BLE001
            result["status"] = "FAILED"
            result["message"] = str(e).splitlines()[0][:500]
        result["finished_at"] = datetime.now(UTC).replace(tzinfo=None)
        results.append(result)

        cur.execute(
            f"""insert into {AUDIT_TABLE} (load_id, load_date, table_name, source_file,
                file_sha256, expected_rows, rows_loaded, rows_in_raw, status,
                started_at, finished_at, message)
                values (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)""",
            tuple(result[k] for k in (
                "load_id", "load_date", "table_name", "source_file", "file_sha256",
                "expected_rows", "rows_loaded", "rows_in_raw", "status",
                "started_at", "finished_at", "message")),
        )
        print(f"  {src.table:<22} expected {job.expected_rows:>9,}  "
              f"loaded {result['rows_loaded']:>9,}  in RAW {result['rows_in_raw']:>9,}  "
              f"{result['status']}" + (f"  ({result['message']})" if result["message"] else ""))
    return results


def all_ok(results: list[dict]) -> bool:
    return all(r["status"] in ("LOADED", "ALREADY_LOADED") for r in results)


def reset_raw(cur) -> None:
    """Empty the 8 raw tables for a rebuild. TRUNCATE (unlike DELETE) also clears COPY's
    load history, so the same files can be loaded again. The audit table is kept."""
    for s in SOURCES_BY_TABLE.values():
        cur.execute(f"truncate table if exists {SCHEMA}.{s.table.upper()}")
        print(f"  truncated {SCHEMA}.{s.table.upper()}")


def non_replay_rows(cur) -> int:
    """Rows in RAW from outside the replay window, e.g. the Phase 2 full snapshot load."""
    cur.execute(
        f"select count(*) from {SCHEMA}.ORDERS "
        "where _load_date not between %(first)s and %(last)s",
        {"first": replay.OPENING_DATE, "last": replay.LAST_DAY},
    )
    return cur.fetchone()[0]


def load_replay(cur, through: date | None) -> bool:
    """Load the next missing replay batch, or every missing batch up to `through`."""
    if table_columns(cur, "orders") and (other := non_replay_rows(cur)):
        print(f"RAW holds {other:,} orders from a non-replay load (the full snapshot). "
              "Replay batches would mix with them. Run --reset-raw --yes first.")
        return False
    snap = None
    while True:
        pending = next_batch(cur)
        if pending is None:
            print(f"Replay complete: every batch up to {replay.LAST_DAY} is in RAW.")
            return True
        day, opening = pending
        if through is not None and day > through:
            print(f"Every batch up to {through} is in RAW.")
            return True
        batch_dir = replay.LANDING_DIR / f"load_date={day.isoformat()}"
        if not (batch_dir / "_manifest.json").exists():
            snap = snap or replay.Snapshot(latest_snapshot_dir())
            replay.write_batch(snap, day, opening)
        load_id = str(uuid.uuid4())
        kind = "opening history" if opening else "daily batch"
        print(f"Load {load_id}: {kind} {day} -> {SCHEMA}")
        if not all_ok(load_files(cur, batch_jobs(day), load_id, day.isoformat())):
            return False
        if through is None:
            return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--only", help="snapshot load: comma-separated tables, e.g. orders")
    mode.add_argument("--next", action="store_true", help="load the next replay batch")
    mode.add_argument("--through", type=date.fromisoformat,
                      help="load every missing replay batch up to this business date")
    mode.add_argument("--reset-raw", action="store_true", help="empty the 8 raw tables")
    parser.add_argument("--yes", action="store_true", help="confirm --reset-raw")
    args = parser.parse_args()

    if args.reset_raw and not args.yes:
        parser.error("--reset-raw empties OLIST_RAW.OLIST; add --yes to confirm")
    if args.through and not replay.OPENING_DATE <= args.through <= replay.LAST_DAY:
        parser.error(f"replay batches run from {replay.OPENING_DATE} to {replay.LAST_DAY}")

    with connect(role=ROLE, warehouse=WAREHOUSE) as conn, conn.cursor() as cur:
        for sql in SETUP_SQL:
            cur.execute(sql)

        if args.reset_raw:
            reset_raw(cur)
            return 0
        if args.next or args.through:
            return 0 if load_replay(cur, args.through) else 1

        # Phase 2: full load of the Kaggle snapshot
        only = None
        if args.only:
            only = {t.strip() for t in args.only.split(",")}
            unknown = only - set(SOURCES_BY_TABLE)
            if unknown:
                parser.error(f"unknown or out-of-scope tables: {sorted(unknown)}")
        load_date, jobs = snapshot_jobs(only)
        load_id = str(uuid.uuid4())
        print(f"Load {load_id}: snapshot {load_date}, {len(jobs)} file(s) -> {SCHEMA}")
        results = load_files(cur, jobs, load_id, load_date)

    write_report(results, load_id, load_date)
    print(f"Report: {REPORT_PATH.relative_to(DOCS_DIR.parent)}")
    return 0 if all_ok(results) else 1


if __name__ == "__main__":
    sys.exit(main())
