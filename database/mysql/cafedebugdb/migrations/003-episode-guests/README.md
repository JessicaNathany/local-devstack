# Episode guest conversion

Use a separate restored catalog for an approved rehearsal. Production execution requires its own approval. The automated runner accepts no connection arguments and creates its own network-isolated MySQL container. It validates the repository seed on a fresh schema, then rehearses conversion and recovery in separate schemas with fictitious people and eight episodes.

## Local checks

From this directory with Python 3 and Docker available, run

```sh
python3 -B -m unittest -v
python3 -B rehearse.py
```

The fixture compares the three table definitions, excluding auto-increment counters. It tests foreign keys, unique credit and position constraints, repeated backfill, metadata, drift, evidence gates, full-text indexing and restoration. It captures ALTER elapsed time including lock acquisition. The shared lock blocks writes. Measure actual lock duration independently during the restored-catalog rehearsal. MySQL 8.0.46 refused INPLACE with error 1846 on this FULLTEXT table. Budget for a table copy, index rebuild, disk space and metadata locks. Do not assume fixture durations predict downtime.

## Protected review

Keep the inventory, review decisions, reports, generated SQL, reference map and dumps outside version control in a restricted location. Set `umask 077`. Export `00-inventory.sql` using the MySQL client's UTF-8 raw batch mode with no column headers, one JSON object per line. Capture every publication state.

Start with an empty decisions file containing `{"profiles": {}, "episodes": {}}`. Use `synthetic.json` as the format example. Each decision includes the exact source, reviewer and either an exclusion reason or evidence with ordered guest references. A reference is a stable ASCII identifier chosen by the editor. Distinct people can have the same name. Review blank, compound and repeated credits and orphan images individually. Keep a verified photo or explicitly use null for unresolved alternatives. Keep conflicting URLs in the report. Record role evidence for description credits. Episode 14 illustrates the distinction between guests, host and interviewer.

```sh
python3 -B review.py "$private/inventory.jsonl" "$private/decisions.json" "$private/report.json"
python3 -B stage.py "$private/report.json" > "$private/stage.sql"
```

The review writes a new private file and returns a failure status for unresolved structured data or changed sources. Use a new report filename on each revision. The deferred list records unknown participation. It does not assert that no guests attended. Preserve the approved report and individual reviewer sign-off. The tool checks structure and consistency. Human approval and backup evidence must be independently verified.

## Rehearsal order and stop conditions

For production and its restored-copy rehearsal use the [guarded runbook](../production/README.md) to assemble these phases with the catalog guards. Use the standalone SQL sequence below only for local rehearsal.

1. Stop writers, verify a restorable frozen backup, record counts, settings, engine, identity of the copy and release revisions. Refresh the source inventory and approve any drift. Keep the public catalog metadata from migration 001 intact.
2. Expand with migration 002 and verify initial versions, then run `01-guest.sql` and `02-appearances.sql`. Start from an empty guest catalog. Stop if existing tables have incompatible definitions or any profile is already in use outside the import.
3. Use a fresh, fail-fast MySQL session. Run the generated staging SQL, `03-backfill.sql`, `04-verify.sql` and then `COMMIT` in that order. On any failure roll back and disconnect. Repeat in another fresh session. Record the exact same reference-to-ID map and ordered credits before proceeding. Preserve the exported map securely. Verify episode metadata and original descriptions against the backup.
4. Drain legacy readers while writers remain paused. In a fresh session stage the same approved report and run `04-verify.sql` again. Record the backup restoration, writer pause, reader drain and protected map export in the release log. Only when each has been independently verified set its corresponding session variable to 1 (`@backup_verified`, `@writers_paused`, `@readers_drained`, `@map_exported`). Run `05-cutover.sql` immediately in that session. DDL commits implicitly. Stop on errors. Never use force mode for conversion.
5. Verify both legacy columns are absent, compare the constraints, index and data again and confirm the temporary import map was removed. Route traffic only to compatible API and client builds. Purge incompatible caches on every instance and downstream cache. Smoke-test public visibility, panel ordering and protected writes before reopening edits.

## Recovery

Pause all writers. Preserve a current snapshot with all post-backup changes, including guest profiles, credit order, versions, episode metadata and counters, plus the approved ID map. Validate the preserved snapshot before restoring the earlier backup to a separate copy. Compare that copy with the frozen inventory. Reapply the reviewed conversion if needed and reconcile every later change against a compatible schema. Compare the complete result with the preserved snapshot. Keep multi-guest edits protected until the serving version can represent them. Never project a panel onto a single legacy name. Clear incompatible caches and repeat both client journeys before reopening writes.

The fixture demonstrates a single known post-backup change. Its reconciliation SQL is specific to that synthetic case. Any unaccounted difference, missing consumer evidence, unmeasured lock window or unverified recovery keeps the release blocked.
