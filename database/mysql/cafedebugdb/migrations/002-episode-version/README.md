# Episode editorial versions

This change belongs to Ticket 02 of the episode guests release. Keep the catalog columns from 001, including both legacy guest fields. A fresh install uses the default in `cafedebug-mysql-create-table.sql`. The named columns in the seed inserts omit `Version`, so every new row starts at 1.

## Schema rehearsal

For production and its restored-copy rehearsal use the [guarded runbook](../production/README.md). Its `versions` phase follows `defer` even with complete media. The standalone steps below are for local testing.

Use a disposable restored catalog with the target MySQL engine, SQL mode and collation. Record the schema and backend revisions, settings, row counts, lock duration and test results. No script selects a database for you.

1. Back up the catalog, verify restoration and pause writes. Record the episode count, metadata and counters. Allow space and time for a table copy because the catalog has a FULLTEXT index.
2. After migration 001, run `01-expand.sql` against the selected copy. Stop on any error. The copy blocks writes. An incompatible existing column causes the ALTER to fail.
3. Run `02-verify.sql`. Expect one compatible column, zero invalid rows and the original episode count. All rows must have initial versions on first expansion. Compare metadata and counters with the backup. Run the same checks on a fresh seeded install.
4. Repeat expansion after an edit and confirm the edited version survives. Never reset existing versions. Keep legacy writers offline during cutover because they cannot advance versions. Restore the verified backup before reopening writes if rehearsal fails.

## Competing writes on disposable MySQL

Use the real API with two independent authenticated clients. Select a disposable episode with a guest. Read its current admin representation twice. Prepare two valid PUT bodies with distinct titles, distinct guest replacements and the same version. Retain the current slug and media fields. Record the initial counters. The winning title and guest must come from the same submission. EF Core InMemory cannot prove atomicity across the episode and its owned guest.

In a separate MySQL session set `@id` to that episode's ID and hold the row while the clients submit both writes in parallel.

```sql
START TRANSACTION;
SELECT Id, `Version`, `View`, `Like` FROM Episode WHERE Id = @id FOR UPDATE;
SELECT COUNT(DISTINCT w.REQUESTING_ENGINE_TRANSACTION_ID) AS waiting_writers
FROM performance_schema.data_lock_waits w
JOIN performance_schema.data_locks b ON b.ENGINE_LOCK_ID = w.BLOCKING_ENGINE_LOCK_ID
WHERE b.THREAD_ID = PS_CURRENT_THREAD_ID() AND b.OBJECT_SCHEMA = DATABASE()
  AND b.OBJECT_NAME = 'Episode';
```

Poll the count until both writers are blocked. Release with `COMMIT` before the API command timeout. If both writers did not reach the lock, release it and repeat the check. Expect one 200 with version increased by one and one 409 with `Episode.VersionConflict` and the winning `currentVersion`. Verify the title, guest, version and counters from a fresh connection. Capture the parameterized EF commands and check both ID and original version in the UPDATE predicate.

Repeat with one waiting PUT. While it waits, increment only `View` and `Like` in the locking session and commit. The edit must succeed, both increments must survive and the episode version must increase exactly once.

Repeat with a waiting DELETE using the current query version. In the locking session update the title and increment `Version` together, then commit. Verify the DELETE predicate uses ID and original version. Expect 409 and the new title intact. Reload and retry DELETE with the new version. Expect 204 and no remaining episode.

For rollback, use an isolated fixture and a temporary BEFORE UPDATE trigger that raises SQLSTATE '45000' for that fixture ID. Warm its public detail and submit an edit. Check the failed write leaves the title, guest and version unchanged from a new session and does not evict the cached detail. Remove the trigger before continuing. Keep deployment blocked until all checks pass.
