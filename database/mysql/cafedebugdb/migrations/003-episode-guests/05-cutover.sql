-- Destructive. In a fresh fail-fast session, stage the report and run 04-verify.sql immediately before this step.
SET SESSION lock_wait_timeout = 5;
SET @can_drop = (@verified_catalog <=> DATABASE()) AND COALESCE(@backup_verified, 0) = 1
    AND COALESCE(@writers_paused, 0) = 1 AND COALESCE(@readers_drained, 0) = 1
    AND COALESCE(@map_exported, 0) = 1;
INSERT INTO ReviewGate VALUES (@can_drop);
SET @drop_started = NOW(6);
SET @ddl = IF(@can_drop,
    'ALTER TABLE Episode DROP COLUMN GuestName, DROP COLUMN GuestAvatarUrl, ALGORITHM=COPY, LOCK=SHARED',
    'DO 0');
PREPARE cutover FROM @ddl;
EXECUTE cutover;
DEALLOCATE PREPARE cutover;
SELECT TIMESTAMPDIFF(MICROSECOND, @drop_started, NOW(6)) AS alter_elapsed_us;
SET @cleanup = IF(@can_drop AND NOT EXISTS (
    SELECT 1 FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE()
    AND TABLE_NAME='Episode' AND COLUMN_NAME IN ('GuestName','GuestAvatarUrl')
), 'DROP TABLE GuestImport', 'DO 0');
PREPARE cleanup FROM @cleanup;
EXECUTE cleanup;
DEALLOCATE PREPARE cleanup;
SET @verified_catalog = NULL;
