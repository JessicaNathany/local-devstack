-- Feed this after generated backfill SQL in the SAME mysql session, without --force.
-- Strict local upgrade only. Keep writers stopped and verify the search collation.
SET SESSION lock_wait_timeout = 5;

CREATE TEMPORARY TABLE CatalogReadiness (
    InvalidCategoryKeys BIGINT,
    DuplicateCategoryKeys BIGINT,
    InvalidEpisodeSlugs BIGINT,
    DuplicateEpisodeSlugs BIGINT,
    MissingOrUnverifiedEpisodeMedia BIGINT,
    CONSTRAINT CatalogReadiness_InvalidCategoryKeys CHECK (InvalidCategoryKeys = 0),
    CONSTRAINT CatalogReadiness_DuplicateCategoryKeys CHECK (DuplicateCategoryKeys = 0),
    CONSTRAINT CatalogReadiness_InvalidEpisodeSlugs CHECK (InvalidEpisodeSlugs = 0),
    CONSTRAINT CatalogReadiness_DuplicateEpisodeSlugs CHECK (DuplicateEpisodeSlugs = 0),
    CONSTRAINT CatalogReadiness_UnverifiedEpisodeMedia CHECK (MissingOrUnverifiedEpisodeMedia = 0)
);

INSERT INTO CatalogReadiness
SELECT
    (SELECT COUNT(*) FROM Category
     WHERE `Key` IS NULL OR NOT REGEXP_LIKE(`Key`, '^[a-z0-9]+(-[a-z0-9]+)*$', 'c')),
    (SELECT COUNT(*) FROM (SELECT `Key` FROM Category GROUP BY `Key` HAVING COUNT(*) > 1) AS duplicates),
    (SELECT COUNT(*) FROM Episode
     WHERE Slug IS NULL OR NOT REGEXP_LIKE(Slug, '^[a-z0-9]+(-[a-z0-9]+)*$', 'c')
         OR REGEXP_LIKE(Slug, '^[0-9]+$', 'c')),
    (SELECT COUNT(*) FROM (SELECT Slug FROM Episode GROUP BY Slug HAVING COUNT(*) > 1) AS duplicates),
    (SELECT COUNT(*) FROM Episode AS e LEFT JOIN CatalogVerifiedMedia AS media ON media.Id = e.Id
     WHERE media.Id IS NULL OR NOT (BINARY e.AudioUrl <=> BINARY media.AudioUrl)
         OR NOT (e.DurationSeconds <=> media.DurationSeconds) OR e.DurationSeconds <= 0);

ALTER TABLE Category -- ok
    MODIFY COLUMN `Key` VARCHAR(50) NOT NULL,  -- ok
    ADD UNIQUE INDEX IX_Category_Key (`Key`), -- ok
    ALGORITHM=INPLACE, LOCK=NONE;

-- MySQL 8.0.46 rejects INPLACE for this FULLTEXT rebuild. COPY blocks writes.
ALTER TABLE Episode
    MODIFY COLUMN Slug VARCHAR(150) NOT NULL, -- added
    MODIFY COLUMN AudioUrl VARCHAR(2000) NOT NULL, -- added
    MODIFY COLUMN DurationSeconds INT NOT NULL, -- added
    ADD CONSTRAINT CK_Episode_DurationSeconds_Positive CHECK (DurationSeconds > 0), -- ok
    ADD UNIQUE INDEX IX_Episode_Slug (Slug), -- added
    ADD INDEX IX_Episode_Status_PublishedAt_Number (Status, PublishedAt, Number), -- ok
    ALGORITHM=COPY, LOCK=SHARED;
