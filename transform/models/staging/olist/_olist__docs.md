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
Deduplicated across raw files on the primary key: raw is append-only, so from the
daily replay (Phase 8) the same key can arrive in several files. The most recently
loaded version wins. No other rows are removed.
{% enddocs %}
