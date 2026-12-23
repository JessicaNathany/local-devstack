-- Local maintenance expansion. Episode writes are blocked during the table copy.
SET SESSION lock_wait_timeout = 5;

-- A previous attempt may have added Category.Key before the Episode ALTER failed.
SET @catalog_expand_category = IF(
    EXISTS (
        SELECT 1 FROM information_schema.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'Category'
          AND COLUMN_NAME = 'Key' AND COLUMN_TYPE = 'varchar(50)' AND IS_NULLABLE = 'YES'
    ),
    'DO 0',
    'ALTER TABLE Category ADD COLUMN `Key` VARCHAR(50) NULL, ALGORITHM=INPLACE, LOCK=NONE'
);
PREPARE catalog_expand_category FROM @catalog_expand_category;
EXECUTE catalog_expand_category;
DEALLOCATE PREPARE catalog_expand_category;

-- COPY preserves the existing FULLTEXT index, which prevents this in-place ALTER.
ALTER TABLE Episode
    ADD COLUMN Slug VARCHAR(150) NULL,
    ADD COLUMN AudioUrl VARCHAR(2000) NULL,
    ADD COLUMN DurationSeconds INT NULL,
    ADD COLUMN GuestName VARCHAR(150) NULL,
    ADD COLUMN GuestAvatarUrl VARCHAR(2000) NULL,
    ALGORITHM=COPY, LOCK=SHARED;
