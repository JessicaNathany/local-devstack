-- Check the deferred schema on both sides of the destructive cutover.
CREATE TEMPORARY TABLE CatalogCutoverGate (
    GuardPassed BOOLEAN NOT NULL CHECK (GuardPassed = 1),
    DurationCheck INT NOT NULL CHECK (DurationCheck = 1),
    CatalogColumns INT NOT NULL CHECK (CatalogColumns = 5),
    CatalogIndexes INT NOT NULL CHECK (CatalogIndexes = 3),
    InvalidVersions BIGINT NOT NULL CHECK (InvalidVersions = 0),
    OrphanCredits BIGINT NOT NULL CHECK (OrphanCredits = 0),
    InvalidPanels BIGINT NOT NULL CHECK (InvalidPanels = 0)
);
INSERT INTO CatalogCutoverGate
SELECT (SELECT COUNT(*) FROM MigrationGuard) = 1,
       (SELECT COUNT(*) FROM information_schema.TABLE_CONSTRAINTS WHERE TABLE_SCHEMA = DATABASE()
        AND TABLE_NAME = 'Episode' AND CONSTRAINT_NAME = 'CK_Episode_DurationSeconds_Positive'
        AND CONSTRAINT_TYPE = 'CHECK' AND ENFORCED = 'YES'),
       (SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() AND (
          (TABLE_NAME = 'Category' AND COLUMN_NAME = 'Key' AND IS_NULLABLE = 'NO')
          OR (TABLE_NAME = 'Episode' AND COLUMN_NAME IN ('Slug','Version') AND IS_NULLABLE = 'NO')
          OR (TABLE_NAME = 'Episode' AND COLUMN_NAME IN ('AudioUrl','DurationSeconds') AND IS_NULLABLE = 'YES'))),
       (SELECT COUNT(*) FROM (
           SELECT TABLE_NAME, INDEX_NAME, NON_UNIQUE, GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX) AS cols
           FROM information_schema.STATISTICS WHERE TABLE_SCHEMA = DATABASE()
           GROUP BY TABLE_NAME, INDEX_NAME, NON_UNIQUE
        ) i WHERE (TABLE_NAME = 'Category' AND INDEX_NAME = 'IX_Category_Key' AND NON_UNIQUE = 0 AND cols = 'Key')
           OR (TABLE_NAME = 'Episode' AND INDEX_NAME = 'IX_Episode_Slug' AND NON_UNIQUE = 0 AND cols = 'Slug')
           OR (TABLE_NAME = 'Episode' AND INDEX_NAME = 'IX_Episode_Status_PublishedAt_Number'
               AND cols = 'Status,PublishedAt,Number')),
       (SELECT COUNT(*) FROM Episode WHERE `Version` <> 1) + (SELECT COUNT(*) FROM Guest WHERE `Version` <> 1),
       (SELECT COUNT(*) FROM EpisodeGuest a LEFT JOIN Guest g ON g.Id = a.GuestId
        LEFT JOIN Episode e ON e.Id = a.EpisodeId WHERE e.Id IS NULL OR g.Id IS NULL),
       (SELECT COUNT(*) FROM (SELECT EpisodeId FROM EpisodeGuest GROUP BY EpisodeId
          HAVING MIN(DisplayOrder) <> 0 OR MAX(DisplayOrder) <> COUNT(*) - 1
             OR COUNT(DISTINCT DisplayOrder) <> COUNT(*) OR COUNT(DISTINCT GuestId) <> COUNT(*)) bad);
