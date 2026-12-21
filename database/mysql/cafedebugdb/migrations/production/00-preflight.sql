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
