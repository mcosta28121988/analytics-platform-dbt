{% docs col_source_file %}
Raw file this row came from (`load_date=<date>/<file>.csv.gz`). Lineage back to the
landed file.
{% enddocs %}

{% docs col_load_id %}
Loader run that brought this row into raw. Joins to `_LOAD_AUDIT` for row counts.
{% enddocs %}

{% docs col_loaded_at %}
When the row was loaded into raw. Deduplication keeps the latest version of a key.
{% enddocs %}

{% docs staging_dedup %}
Deduplicated across raw files on the primary key with the `latest_version` macro: raw
is append-only, so with the daily replay (ADR 0003) the same key arrives in several
files, one per change. The version with the newest business date (`_load_date`) wins,
then the newest load. No other rows are removed.
{% enddocs %}

{% docs col_load_date %}
Business date of the batch that delivered the row: the snapshot date for a full load,
the simulated day for a replay batch (ADR 0003).
{% enddocs %}
