-- Both initial verification and later playback enforcement start from this schema.
-- Edited versions may have advanced by the later window.
CREATE TEMPORARY TABLE GuestCleanupGate (
    LegacyColumns INT NOT NULL CHECK (LegacyColumns = 0),
    ImportTables INT NOT NULL CHECK (ImportTables = 0),
    NullablePlaybackColumns INT NOT NULL CHECK (NullablePlaybackColumns = 2)
);
INSERT INTO GuestCleanupGate
SELECT (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME = 'Episode' AND COLUMN_NAME IN ('GuestName','GuestAvatarUrl')),
       (SELECT COUNT(*) FROM information_schema.TABLES
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'GuestImport'),
       (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME = 'Episode' AND COLUMN_NAME IN ('AudioUrl','DurationSeconds') AND IS_NULLABLE = 'YES');
SELECT (SELECT COUNT(*) FROM Guest) AS profiles, (SELECT COUNT(*) FROM EpisodeGuest) AS credits;
