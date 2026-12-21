# Migration 001 · public episode catalog

This standalone strict upgrade is for local catalogs with complete media. For production and its restored-copy rehearsal, follow the [guarded runbook](../production/README.md) even when all media is verified. It reuses the expansion and exports below. Never mix `03-enforce.sql` or the local wrapper with its phases.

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

The local schema inherits `utf8mb4_unicode_ci`. Verify accent-insensitive LIKE against each effective collation. Review incompatible columns separately before continuing.

MySQL 8.0.46 rejected in-place Episode expansion and strict enforcement with the existing FULLTEXT index. Both Episode ALTERs use `ALGORITHM=COPY, LOCK=SHARED`, preserving the index and blocking writes during each copy. Allow space for the rebuild. The five-second metadata lock wait does not bound copy time.

### Existing local volumes

If an earlier attempt added nullable `Category.Key` and failed before adding the Episode columns, run the updated `01-expand.sql` directly. It skips the existing nullable key and applies the Episode change. If the Episode columns are already present, continue to backfill.

After expansion, run the local wrapper to complete steps 2 and 3 in one MySQL connection. From the repository root, choose the command that matches your data:

```sh
./database/mysql/cafedebugdb/migrations/001-public-episode-catalog/backfill-local.sh --seed-audio
./database/mysql/cafedebugdb/migrations/001-public-episode-catalog/backfill-local.sh --media-csv /path/to/verified-media.csv
```

Use `--seed-audio` only for disposable local seed rows. The wrapper stops the Compose API before exporting and runs the checked-in enforcement SQL unchanged. Keep the API offline through 002 and 003.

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

Review the generated mapping before running it. It reserves existing identifiers, resolves generated collisions by row ID, and updates only missing fields. Partial media CSVs are allowed for backfill. Investigate invalid existing values or metadata disagreements individually and correct them in a reviewed data change. Refresh the exports and regenerate the SQL with a complete matching CSV before enforcement.

## 3. Enforce locally

Keep writers stopped. Feed both files to one fresh MySQL connection so the gate can read the temporary `CatalogVerifiedMedia` table. Running the files in separate connections causes error 1146.

```sh
cat backfill.sql 03-enforce.sql | mysql DATABASE
```

On failure stop and inspect both tables. The backfill commits before enforcement. A failed readiness check blocks both ALTERs, but an Episode ALTER failure (including error 1845 from the earlier script) can leave `Category.Key` required and indexed. Do not replay the whole script in that state. Restore the verified pre-upgrade copy or verify the Category definition and rerun the generated backfill, readiness checks and only the outstanding Episode ALTER in one reviewed session.

Verify counts, relationships, required fields, the duration check, unique keys, publication index and FULLTEXT. Complete [002](../002-episode-version/README.md) and [003](../003-episode-guests/README.md) before starting a compatible API. Smoke-test slug resolution, category filters, accent search, publication cutoff, ordering and playback. After guest cutover follow [003 recovery](../003-episode-guests/README.md#recovery) on failure.
