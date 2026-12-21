-- Run during the editorial write pause after the public catalog migration.
-- A table copy can block writes. Existing rows receive version 1 from the default.
SET SESSION lock_wait_timeout = 5;

SET @episode_version_ddl = IF(
    EXISTS (
        SELECT 1 FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'Episode'
          AND COLUMN_NAME = 'Version' AND COLUMN_TYPE = 'bigint'
          AND IS_NULLABLE = 'NO' AND COLUMN_DEFAULT = '1'
    ),
    'DO 0',
    'ALTER TABLE Episode ADD COLUMN `Version` BIGINT NOT NULL DEFAULT 1, ALGORITHM=COPY, LOCK=SHARED'
);
PREPARE episode_version_statement FROM @episode_version_ddl;
EXECUTE episode_version_statement;
DEALLOCATE PREPARE episode_version_statement;
