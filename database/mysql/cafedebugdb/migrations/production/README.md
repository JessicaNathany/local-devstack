# Production episode catalog migration

Use these guarded phases for **all** production upgrades and restored-copy rehearsals, even with a complete media manifest. The initial `cutover` and `verify` gates require nullable playback columns and frozen versions at 1. Standalone [001 enforcement](../001-public-episode-catalog/README.md), the local wrapper and fresh setup produce a different schema. Never run them in this sequence.

This maintenance path covers catalog identifiers, episode versions and ordered guest credits. It accepts SQL `NULL` for either missing playback field. It keeps the original page URL, existing media, publication state, counters and descriptions. A supplied duration must be positive. Never substitute seed audio, the episode page, an empty URL or a zero duration.

**Coordinate deployment before merging.** Hold automatic deployments from `main` or delay application merges through `verify`. Rehearse the exact [backend #89](https://github.com/JessicaNathany/cafedebug-backend.api/pull/89) and [web and admin #32](https://github.com/JessicaNathany/cafedebug-ui/pull/32) builds against a restored copy. Confirm that existing episodes remain readable and editable with either or both fields missing, a URL alone enables playback, blank edits preserve saved values and new episodes require both fields. Stop before cutover if these checks fail.

## Prepare a reviewed maintenance window

1. Run [00-preflight.sql](00-preflight.sql) read-only on an authorized restore. Confirm the database, server UUID, row count, engine, SQL mode, collation, columns, indexes and foreign keys. Compare with the legacy schema. Use MySQL 8.0.16+ with enforced checks and strict mode. Verify disk space for a table copy and FULLTEXT rebuild. Rehearse lock durations on the target version and volume. `COPY, LOCK=SHARED` blocks writes. The five-second lock wait does not cap copy time.
2. Resolve orphan categories and unsupported statuses through separate reviewed corrections. The development snapshot had status `7` on ID 117. Neither that ID nor its intended visibility is assumed here. No batch remaps statuses. Repeat preflight after corrections.
3. Pause all writers, including engagement counters. Restore and compare a frozen backup before proceeding. Keep schema definitions, counts, the original inventory, decisions, identity maps, SQL and results in a restricted directory outside Git. Use a fresh directory per attempt. Obtain separate production approval before applying any batch to a live target.

Review historical editor findings by episode ID. The SQL flags likely validation failures, so confirm them in the release editor on the restore and track corrections separately. Check duplicate episode numbers in the client without renumbering the catalog automatically. The preflight reports field names without exposing URL values. Playback gaps are reported by the playback inventory after expansion and can remain through cutover.

From this directory set `umask 077` and point `$private` at the restricted directory. Create `$private/settings.sql` with literal values from the reviewed preflight. Leave flags at zero until their evidence is verified. Never derive expected values from the current connection at execution time.

```sql
SET @expected_database = NULL, @expected_server_uuid = NULL, @expected_episodes = NULL;
SET @backup_verified = 0, @writers_paused = 0, @defer_playback = 0;
SET @readers_drained = 0, @map_exported = 0;
```

Set `@backup_verified` and `@writers_paused` to 1 only after step 3. Set `@defer_playback` to 1 for the initial migration even with complete media. This defers the NOT NULL constraints only. The assembler reads trusted SQL inputs and writes a new file without opening a database connection or overwriting a prior batch.

```sh
python3 -B assemble.py expand "$private"
```

Replace `expand` with one phase name below. Inspect the generated `phase-<name>.sql` before executing it. Use one fresh MySQL batch connection per file with the reviewed database explicitly selected, UTF-8, no automatic reconnect and no `--force`. Stop at the first error. Never run the fragments independently. The temporary guard, media table and approval tables are session-scoped.

## Phase order

| Phase | Inputs and required evidence |
| --- | --- |
| `expand` | Reuses 001 expansion. Run once on the legacy schema. If already expanded, check all five nullable Episode columns and nullable Category.Key against 001 before skipping. Stop on incompatible or partially enforced schemas. |
| `backfill` | Export fresh categories and episodes and generate `backfill.sql` as below. Review it and run the batch twice in separate connections. Verify identical slugs, keys and media. Save the missing-media inventory. |
| `defer` | Replays the backfill and checks identifiers, provided media and manifest matches in one session. Adds required unique keys and slugs, the publication index and positive-duration check. Media stays nullable. Run once instead of 001 enforcement. |
| `versions` | Runs 002 expansion and verification. Require one compatible column, zero invalid rows and all frozen episodes at version 1. |
| `guest-tables` | First prepare the approved guest report below. Start with no pre-existing guest tables or import map on the first run. Inspect the two resulting table definitions. |
| `import` | Uses `stage.sql`. Run twice in independent sessions. Compare reference-to-ID exports, ordered credits, counts, original descriptions and unrelated metadata. Save the protected map before removal. |
| `cutover` | **Destructive.** Confirm compatible consumers, stop readers, verify drain and set `@readers_drained` and `@map_exported` to 1 in settings before assembling. Revalidates the staged mapping and drops both singular guest columns and the import map. |
| `verify` | Run immediately while writes remain paused. Check the schema, FULLTEXT, versions, guest order, totals and playback inventory. Compare the final tables against the frozen data and reviewed mapping. |

Only after `verify` passes, deploy the approved backend followed by web and admin while traffic remains drained. Follow the backend's `DEPLOYMENT.md` catalog rollout. Confirm revisions, clear caches across instances and downstream, check readiness and smoke-test public and authenticated behavior, guest order and playback. Reopen traffic and writes and restore normal deployment triggers only after validation.

Use the two [001 catalog exports](../001-public-episode-catalog/README.md#2-backfill) after expansion. Include verified direct audio URLs and measured durations in `media.csv`. When none are verified, use a file containing only the header `id,audio_url,duration_seconds`. Keep incomplete rows out of that file. Inspect existing partial values before filling gaps. The generator commits batches and only fills missing fields. Resolve disagreements separately.

```sh
python3 -B ../001-public-episode-catalog/prepare-backfill.py \
  "$private/categories.jsonl" "$private/episodes.jsonl" "$private/media.csv" > "$private/backfill.sql"
```

Use [003 protected review](../003-episode-guests/README.md#protected-review) to export the frozen inventory, reconcile every structured credit or exclusion and generate `$private/stage.sql`. Deferred descriptions can remain in the backlog. Do not use synthetic decisions on a real catalog.

## Later playback enforcement

Use [playback-inventory.sql](playback-inventory.sql) to list missing fields without exposing URLs. In a later approved window repeat preflight, writer pause, verified backup and fresh exports. Regenerate settings for the current target and count in a new private directory. Use `backfill` for partial catch-up.

When the CSV covers **every** episode, including populated rows, assemble `require` with the new `backfill.sql`. It checks guest cleanup and nullable media before applying the backfill. The backfill commits fills even if the subsequent exact URL, duration or coverage checks fail. Only a match permits the write-blocking copy to make both columns required. Confirm zero missing fields, retained indexes, versions, ordered credits and actual playback. Do not replay `defer`, initial `verify`, `require` after success or 001 enforcement.

## Interruption and recovery

MySQL DDL commits independently. On error keep writers stopped, inspect `SHOW CREATE TABLE` and compare data before resuming only unapplied steps. Regenerate stale exports. After column removal the old API cannot serve this schema. Preserve the current catalog and map before restoring the frozen backup to a separate copy. Follow [003 recovery](../003-episode-guests/README.md#recovery) to reapply the conversion and reconcile all later edits, media, versions and counters. Compare every row, including every ordered appearance, before routing traffic to a compatible pair.

## Isolated validation

Run `python3 -B test-production.py` for missing and partial media, then `python3 -B test-production.py --complete` for complete media and a separate strict 001 catalog. Each run creates and removes a network-isolated MySQL 8.0 container with 209 synthetic episodes and accepts no target connection. Both exercise guarded cutover, premature enforcement rejection and later enforcement after an edit. The separate 003 rehearsal covers recovery after a new panel edit.
