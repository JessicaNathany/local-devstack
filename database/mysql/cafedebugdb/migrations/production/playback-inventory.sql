-- Read only, after expansion. Keep this list outside Git.
SELECT COUNT(*) AS episodes, COUNT(AudioUrl) AS with_url, COUNT(DurationSeconds) AS with_duration,
       COUNT(CASE WHEN AudioUrl IS NULL OR DurationSeconds IS NULL THEN 1 END) AS missing_playback
FROM Episode;
SELECT Id, Number, Status, AudioUrl IS NULL AS missing_url, DurationSeconds IS NULL AS missing_duration
FROM Episode WHERE AudioUrl IS NULL OR DurationSeconds IS NULL ORDER BY Id;
