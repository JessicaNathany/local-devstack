-- One frozen legacy catalog. Keep the generated ID map through verification and export it before cleanup.
CREATE TABLE IF NOT EXISTS GuestImport (
    Id INT AUTO_INCREMENT PRIMARY KEY, Ref VARBINARY(64) NOT NULL UNIQUE
) ENGINE=InnoDB;

START TRANSACTION;
INSERT INTO ReviewGate SELECT NOT EXISTS (
    SELECT 1 FROM Guest g LEFT JOIN GuestImport m ON g.Id = m.Id WHERE m.Id IS NULL
);
INSERT INTO GuestImport (Ref)
SELECT p.Ref FROM ApprovedProfile p LEFT JOIN GuestImport m ON m.Ref = p.Ref
WHERE m.Id IS NULL ORDER BY p.Ref;

INSERT INTO Guest (Id, Name, ProfilePhotoUrl)
SELECT m.Id, p.Name, p.Photo FROM ApprovedProfile p JOIN GuestImport m USING (Ref)
LEFT JOIN Guest g ON g.Id = m.Id WHERE g.Id IS NULL;

INSERT INTO EpisodeGuest (EpisodeId, GuestId, DisplayOrder)
SELECT c.EpisodeId, m.Id, c.PositionIndex FROM ApprovedCredit c JOIN GuestImport m USING (Ref)
LEFT JOIN EpisodeGuest a ON a.EpisodeId = c.EpisodeId AND a.GuestId = m.Id
WHERE a.GuestId IS NULL;
-- In this session run 04-verify.sql before COMMIT. Abort and roll back on any error.
