-- Prepend the operator's reviewed session settings. Abort on the first error.
SET SESSION lock_wait_timeout = 5;
SET SESSION innodb_lock_wait_timeout = 5;
CREATE TEMPORARY TABLE MigrationGuard (
    TargetMatches BOOLEAN NOT NULL CHECK (TargetMatches = 1),
    BackupRestored BOOLEAN NOT NULL CHECK (BackupRestored = 1),
    WritersPaused BOOLEAN NOT NULL CHECK (WritersPaused = 1),
    SupportedSchema BOOLEAN NOT NULL CHECK (SupportedSchema = 1),
    InvalidStatuses BIGINT NOT NULL CHECK (InvalidStatuses = 0),
    OrphanEpisodes BIGINT NOT NULL CHECK (OrphanEpisodes = 0)
);
INSERT INTO MigrationGuard
SELECT BINARY DATABASE() <=> BINARY @expected_database
       AND @@server_uuid <=> @expected_server_uuid
       AND (SELECT COUNT(*) FROM Episode) <=> @expected_episodes,
       COALESCE(@backup_verified, 0), COALESCE(@writers_paused, 0),
       @@SESSION.foreign_key_checks = 1 AND @@SESSION.unique_checks = 1
       AND @@SESSION.sql_mode REGEXP 'STRICT_(TRANS_TABLES|ALL_TABLES)'
       AND (SELECT COUNT(*) FROM information_schema.TABLES
            WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME IN ('Episode','Category') AND ENGINE = 'InnoDB') = 2
       AND (SELECT GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX)
            FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE()
            AND TABLE_NAME = 'Episode' AND INDEX_NAME = 'ft_episode_title_description'
            AND INDEX_TYPE = 'FULLTEXT') = 'Title,Description',
       (SELECT COUNT(*) FROM Episode
        WHERE Status IS NULL OR BINARY LOWER(Status) NOT IN ('draft','scheduled','published','archived')),
       (SELECT COUNT(*) FROM Episode e LEFT JOIN Category c ON c.Id = e.CategoryId WHERE c.Id IS NULL);
