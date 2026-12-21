-- Read-only checks. Expect one compatible column and zero invalid rows.
SELECT VERSION() AS mysql_version, @@SESSION.sql_mode AS sql_mode,
       ENGINE, TABLE_COLLATION
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'Episode';

SELECT COUNT(*) AS compatible_columns
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'Episode'
  AND COLUMN_NAME = 'Version' AND COLUMN_TYPE = 'bigint'
  AND IS_NULLABLE = 'NO' AND COLUMN_DEFAULT = '1';

SELECT COUNT(*) AS episodes, COUNT(CASE WHEN `Version` IS NULL OR `Version` < 1 THEN 1 END) AS invalid_rows,
       COUNT(CASE WHEN `Version` = 1 THEN 1 END) AS initial_versions
FROM Episode;
