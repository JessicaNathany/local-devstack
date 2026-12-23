-- Initial production enforcement for all manifests. Run once in the assembled defer phase.
CREATE TEMPORARY TABLE DeferredCatalogGate (
    Approved BOOLEAN NOT NULL CHECK (Approved = 1),
    InvalidKeys BIGINT NOT NULL CHECK (InvalidKeys = 0),
    DuplicateKeys BIGINT NOT NULL CHECK (DuplicateKeys = 0),
    InvalidSlugs BIGINT NOT NULL CHECK (InvalidSlugs = 0),
    DuplicateSlugs BIGINT NOT NULL CHECK (DuplicateSlugs = 0),
    InvalidMedia BIGINT NOT NULL CHECK (InvalidMedia = 0),
    ManifestMismatch BIGINT NOT NULL CHECK (ManifestMismatch = 0)
);
INSERT INTO DeferredCatalogGate
SELECT (SELECT COUNT(*) FROM MigrationGuard) = 1 AND COALESCE(@defer_playback, 0) = 1,
       (SELECT COUNT(*) FROM Category
        WHERE `Key` IS NULL OR NOT REGEXP_LIKE(`Key`, '^[a-z0-9]+(-[a-z0-9]+)*$', 'c')),
       (SELECT COUNT(*) FROM (SELECT `Key` FROM Category GROUP BY `Key` HAVING COUNT(*) > 1) d),
       (SELECT COUNT(*) FROM Episode
        WHERE Slug IS NULL OR NOT REGEXP_LIKE(Slug, '^[a-z0-9]+(-[a-z0-9]+)*$', 'c')
           OR REGEXP_LIKE(Slug, '^[0-9]+$', 'c')),
       (SELECT COUNT(*) FROM (SELECT Slug FROM Episode GROUP BY Slug HAVING COUNT(*) > 1) d),
       (SELECT COUNT(*) FROM Episode WHERE DurationSeconds <= 0
        OR (AudioUrl IS NOT NULL AND NOT REGEXP_LIKE(AudioUrl, '^https?://[^/[:space:]]+[^[:space:]]*$', 'i'))),
       (SELECT COUNT(*) FROM CatalogVerifiedMedia m LEFT JOIN Episode e ON e.Id = m.Id
        WHERE e.Id IS NULL OR NOT (BINARY m.AudioUrl <=> BINARY e.AudioUrl)
           OR NOT (m.DurationSeconds <=> e.DurationSeconds));

ALTER TABLE Category
    MODIFY COLUMN `Key` VARCHAR(50) NOT NULL,
    ADD UNIQUE INDEX IX_Category_Key (`Key`),
    ALGORITHM=INPLACE, LOCK=NONE;

-- A CHECK allows SQL NULL. Keep both media columns nullable until the verified catch-up.
ALTER TABLE Episode
    MODIFY COLUMN Slug VARCHAR(150) NOT NULL,
    ADD CONSTRAINT CK_Episode_DurationSeconds_Positive CHECK (DurationSeconds > 0),
    ADD UNIQUE INDEX IX_Episode_Slug (Slug),
    ADD INDEX IX_Episode_Status_PublishedAt_Number (Status, PublishedAt, Number),
    ALGORITHM=COPY, LOCK=SHARED;
