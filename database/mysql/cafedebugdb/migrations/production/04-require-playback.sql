-- Later maintenance window only. Run after guard.sql and a fresh complete verified backfill.
CREATE TEMPORARY TABLE PlaybackGate (
    GuardPassed BOOLEAN NOT NULL CHECK (GuardPassed = 1),
    MismatchedEpisodes BIGINT NOT NULL CHECK (MismatchedEpisodes = 0),
    ExactCount BOOLEAN NOT NULL CHECK (ExactCount = 1)
);
-- MySQL cannot reference a temporary table twice in a single query.
SELECT COUNT(*) INTO @manifest_count FROM CatalogVerifiedMedia;
INSERT INTO PlaybackGate
SELECT (SELECT COUNT(*) FROM MigrationGuard) = 1,
       (SELECT COUNT(*) FROM Episode e LEFT JOIN CatalogVerifiedMedia m ON m.Id = e.Id
        WHERE m.Id IS NULL OR NOT (BINARY e.AudioUrl <=> BINARY m.AudioUrl)
           OR NOT (e.DurationSeconds <=> m.DurationSeconds) OR e.DurationSeconds <= 0),
       @manifest_count = (SELECT COUNT(*) FROM Episode);

ALTER TABLE Episode
    MODIFY COLUMN AudioUrl VARCHAR(2000) NOT NULL,
    MODIFY COLUMN DurationSeconds INT NOT NULL,
    ALGORITHM=COPY, LOCK=SHARED;
