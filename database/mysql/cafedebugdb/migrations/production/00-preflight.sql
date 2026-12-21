-- Read only. Works before any catalog columns exist.
SELECT DATABASE() AS target_database, @@server_uuid AS server_uuid, VERSION() AS mysql_version,
       @@SESSION.sql_mode AS sql_mode, @@SESSION.collation_database AS database_collation;
SELECT TABLE_NAME, ENGINE, TABLE_COLLATION, DATA_LENGTH, INDEX_LENGTH
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = DATABASE()
  AND TABLE_NAME IN ('Category','Episode','Guest','EpisodeGuest','GuestImport');
SHOW CREATE TABLE Category;
SHOW CREATE TABLE Episode;
SELECT COUNT(*) AS episodes FROM Episode;
SELECT Status, COUNT(*) AS episodes FROM Episode GROUP BY Status ORDER BY Status;
SELECT Id, Number, Status FROM Episode
WHERE Status IS NULL OR BINARY LOWER(Status) NOT IN ('draft','scheduled','published','archived')
ORDER BY Id;
SELECT e.Id, e.CategoryId FROM Episode e
LEFT JOIN Category c ON c.Id = e.CategoryId WHERE c.Id IS NULL;

-- Report row identifiers only. These SQL checks flag likely editor validation failures.
WITH issues AS (
    SELECT Id, Number, 'title' AS issue FROM Episode
    WHERE Title IS NULL OR Title NOT REGEXP '[^[:space:]]' OR CHAR_LENGTH(Title) NOT BETWEEN 3 AND 200
    UNION ALL
    SELECT Id, Number, 'description' FROM Episode
    WHERE Description IS NULL OR Description NOT REGEXP '[^[:space:]]' OR CHAR_LENGTH(Description) < 10
    UNION ALL
    SELECT Id, Number, 'short_description' FROM Episode
    WHERE ShortDescription IS NULL OR ShortDescription NOT REGEXP '[^[:space:]]'
       OR CHAR_LENGTH(ShortDescription) NOT BETWEEN 10 AND 500
    UNION ALL
    SELECT Id, Number, 'episode_url' FROM Episode
    WHERE Url IS NULL OR CHAR_LENGTH(Url) > 2000
       OR NOT REGEXP_LIKE(Url, '^https?://[^/?#[:space:]]+[^[:space:]]*$', 'i')
    UNION ALL
    SELECT Id, Number, 'image_url' FROM Episode
    WHERE ImageUrl IS NULL OR CHAR_LENGTH(ImageUrl) > 2000
       OR NOT REGEXP_LIKE(ImageUrl, '^https?://[^/?#[:space:]]+/[^?#[:space:]]*[.](jpg|jpeg|png|gif|webp|svg)([?#][^[:space:]]*)?$', 'i')
    UNION ALL
    SELECT Id, Number, 'nonpositive_episode_number' FROM Episode WHERE Number IS NULL OR Number <= 0
    UNION ALL
    SELECT Id, Number, 'missing_publication_date' FROM Episode
    WHERE PublishedAt IS NULL OR YEAR(PublishedAt) = 0
)
SELECT Id, Number, issue FROM issues ORDER BY Id, issue;

-- Episode numbers need not be unique. Report collisions for client validation.
SELECT e.Id, e.Number, 'duplicate_episode_number' AS issue
FROM Episode e JOIN (SELECT Number FROM Episode GROUP BY Number HAVING COUNT(*) > 1) d USING (Number)
ORDER BY e.Number, e.Id;
