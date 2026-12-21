# Migration 001 · public episode catalog

This is the strict path. For a temporary nullable playback schema, follow the [production runbook](../production/README.md) instead of running `03-enforce.sql`. The two paths create the same indexes.

Use MySQL 8.0 with enforced CHECK constraints (8.0.16 or later). Run this migration separately from API deployment. Take a restorable backup, test its restore, and rehearse on a copy using the exact target server version and schema. Use the mysql client in batch mode without `--force`. MySQL commits each ALTER independently. After an interruption, inspect `SHOW CREATE TABLE` and resume with only the unapplied ALTER statements.

## 1. Expand the schema

For local development, run `01-expand.sql` against the selected database with the API stopped. Check the character sets and collations of the searched columns:

```sql
SELECT TABLE_NAME, COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE, COLLATION_NAME
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE()
  AND ((TABLE_NAME = 'Episode' AND COLUMN_NAME IN ('Title', 'ShortDescription', 'GuestName'))
       OR (TABLE_NAME = 'Category' AND COLUMN_NAME = 'Name'));
```

The local schema inherits `utf8mb4_unicode_ci`. For each incompatible production column, prepare a separate ALTER using `utf8mb4_unicode_ci` (or the target's `utf8mb4_0900_ai_ci` standard), retaining the full definition from `SHOW CREATE TABLE`. Rehearse that ALTER with the same lock budget as the schema migration. Verify accent-insensitive LIKE against each effective collation.

MySQL 8.0.46 rejected the in-place Episode expansion on the devstack baseline because of its existing FULLTEXT index. The local expansion script uses `ALGORITHM=COPY, LOCK=SHARED` for Episode, which preserves the index and blocks writes during the copy. Its five-second metadata lock wait limit does not limit copy time. For production targets that require uninterrupted writes, rehearse an online shadow-table change with the DBA before applying any ALTER. Include foreign keys, FULLTEXT, triggers, concurrent writes, cutover locks, and rollback in the rehearsal.

### Existing local volumes

If an earlier attempt added nullable `Category.Key` and failed before adding the Episode columns, run the updated `01-expand.sql` directly. It skips the existing nullable key and applies the Episode change. If the Episode columns are already present, continue to backfill.

After expansion, run the local wrapper to complete steps 2 and 3 in one MySQL connection. From the repository root, choose the command that matches your data:

```sh
./database/mysql/cafedebugdb/migrations/001-public-episode-catalog/backfill-local.sh --seed-audio
./database/mysql/cafedebugdb/migrations/001-public-episode-catalog/backfill-local.sh --media-csv /path/to/verified-media.csv
```

Use `--seed-audio` only for local seed rows. The wrapper stops the Compose API before applying the backfill and uses the local maintenance variant of enforcement. Run `./devstack -up` after it succeeds.

## 2. Backfill

Run these exports as UTF-8 JSON lines, for example with `mysql --default-character-set=utf8mb4 --batch --skip-column-names --raw DATABASE -e '…'`, and redirect each result to its own file:

```sql
SELECT JSON_OBJECT('kind','category','id',Id,'name',Name,'key',`Key`)
FROM Category ORDER BY Id;

SELECT JSON_OBJECT('kind','episode','id',Id,'number',Number,'title',Title,'slug',Slug)
FROM Episode ORDER BY Id;
```

Prepare a UTF-8 CSV with the header `id,audio_url,duration_seconds`. Match each ID to its episode in the podcast host or feed. Verify that the URL delivers browser-playable audio and that the duration in whole seconds matches the audio. Include already populated episodes in the CSV so the final gate can verify their stored values. Keep this file and generated SQL in a restricted working directory outside Git.

```sh
python3 prepare-backfill.py categories.jsonl episodes.jsonl verified-media.csv > backfill.sql
mysql DATABASE < backfill.sql
```

Review the generated mapping before running it. It reserves existing identifiers, resolves generated collisions by row ID, and updates only missing fields. Partial media CSVs are allowed for backfill. Investigate invalid existing values or metadata disagreements individually and correct them in a reviewed data change. The enforcement gate requires a complete, matching CSV. Refresh the exports and regenerate the SQL after deploying compatible writers and before final catch-up.

## 3. Enforce and release

Verify that every live writer supplies valid keys, slugs, direct audio URLs and positive durations. Keep the existing catalog serving until enforcement and smoke tests succeed. The current backend admin request models need writer changes before this gate can pass.

```sh
cat backfill.sql 03-enforce.sql | mysql DATABASE
```

Use one session so the gate can compare live rows against the verified media table. A failed CHECK names the failing gate. If any row lacks verified media, stop before enforcing the constraints or releasing the public API. If a rehearsal requires a shadow-table method, run the readiness checks before cutover and keep the checks and schema definitions in the approved deployment procedure.

If MySQL reports error 1146 for `CatalogVerifiedMedia`, generate `backfill.sql` in step 2 and retry with both scripts piped into one fresh mysql connection. The backfill creates that temporary table, and closing the connection discards it even if the row updates committed. For local databases, pipe the maintenance variant of enforcement after the backfill.

Verify row counts and relationships, constraints, index definitions, canonical resolution, category filters, accent search, publication cutoff, and ordering. Compare `EXPLAIN ANALYZE` for slug lookup, default listing, category filtering, and text search. Smoke-test audio playback before routing public traffic. If the release fails, route catalog reads back to the prior implementation and retain the compatible writers and added schema.
