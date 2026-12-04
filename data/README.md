# data/ (local only, gitignored)

Everything in this folder except this README is ignored by Git.

```
data/
  raw/olist/snapshot_date=YYYY-MM-DD/   # immutable Kaggle download + _manifest.json
  landing/olist/load_date=YYYY-MM-DD/   # daily replay batches (ADR 0003) + _manifest.json
```

Rebuild it at any time: `python -m olist_ingest.download` for the snapshot, then
`python -m olist_ingest.replay --opening` and `--through <date>` for the replay batches.
The replay is deterministic, so regenerated batches are byte-identical.
