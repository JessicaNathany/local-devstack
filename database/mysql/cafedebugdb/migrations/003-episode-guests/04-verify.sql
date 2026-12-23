-- Run with a fail-fast client. Check both directions through counts and unique keys.
SET @verified_catalog = NULL;
DELETE FROM ReviewGate;
INSERT INTO ReviewGate SELECT (SELECT COUNT(*) FROM ApprovedSource) = (SELECT COUNT(*) FROM Episode);
INSERT INTO ReviewGate SELECT NOT EXISTS (
    SELECT 1 FROM ApprovedSource s LEFT JOIN Episode e USING (Id)
    WHERE e.Id IS NULL OR e.`Version` <> 1
       OR NOT (BINARY s.LegacyName <=> BINARY e.GuestName)
       OR NOT (BINARY s.Photo <=> BINARY e.GuestAvatarUrl)
       OR BINARY s.Status <> BINARY e.Status OR BINARY s.Description <> BINARY e.Description
);
INSERT INTO ReviewGate SELECT (SELECT COUNT(*) FROM ApprovedProfile) = (SELECT COUNT(*) FROM Guest);
INSERT INTO ReviewGate SELECT (SELECT COUNT(*) FROM GuestImport) = (SELECT COUNT(*) FROM Guest);
INSERT INTO ReviewGate SELECT NOT EXISTS (
    SELECT 1 FROM ApprovedProfile p LEFT JOIN GuestImport m USING (Ref) LEFT JOIN Guest g ON g.Id = m.Id
    WHERE g.Id IS NULL OR g.`Version` <> 1 OR g.IsRetired OR BINARY p.Name <> BINARY g.Name
       OR NOT (BINARY p.Photo <=> BINARY g.ProfilePhotoUrl)
);
INSERT INTO ReviewGate SELECT (SELECT COUNT(*) FROM ApprovedCredit) = (SELECT COUNT(*) FROM EpisodeGuest);
INSERT INTO ReviewGate SELECT NOT EXISTS (
    SELECT 1 FROM ApprovedCredit c LEFT JOIN GuestImport m USING (Ref)
    LEFT JOIN EpisodeGuest a ON a.EpisodeId = c.EpisodeId AND a.GuestId = m.Id
    WHERE a.GuestId IS NULL OR a.DisplayOrder <> c.PositionIndex
);
SELECT Ref, Id FROM GuestImport ORDER BY Ref;
-- Only successful assertions add a row, even when a client continues after SQL errors.
SELECT IF(COUNT(*) = 7, DATABASE(), NULL) INTO @verified_catalog FROM ReviewGate;
