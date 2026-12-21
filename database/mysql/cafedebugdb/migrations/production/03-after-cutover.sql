CREATE TEMPORARY TABLE GuestCleanupGate (
    LegacyColumns INT NOT NULL CHECK (LegacyColumns = 0),
    ImportTables INT NOT NULL CHECK (ImportTables = 0)
);
INSERT INTO GuestCleanupGate
SELECT (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME = 'Episode' AND COLUMN_NAME IN ('GuestName','GuestAvatarUrl')),
       (SELECT COUNT(*) FROM information_schema.TABLES
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'GuestImport');
SELECT (SELECT COUNT(*) FROM Guest) AS profiles, (SELECT COUNT(*) FROM EpisodeGuest) AS credits;
