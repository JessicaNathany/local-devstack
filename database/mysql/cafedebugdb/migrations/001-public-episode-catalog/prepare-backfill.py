#!/usr/bin/env python3
"""Generate reviewable SQL from catalog JSON lines and verified media CSV."""

import argparse
import csv
import json
import re
import unicodedata
from pathlib import Path
from urllib.parse import urlsplit


def normalize(value):
    ascii_value = unicodedata.normalize("NFKD", value.lower()).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "-", ascii_value).strip("-")


def canonical_values(rows, column, limit, candidate):
    reserved = set()
    for row in rows:
        value = row[column]
        if value in (None, ""):
            continue
        if len(value) > limit or not re.fullmatch(r"[a-z0-9]+(?:-[a-z0-9]+)*", value):
            raise ValueError(f"Invalid existing {column} on row {row['id']}: {value!r}")
        if column == "slug" and value.isdigit():
            raise ValueError(f"Numeric slug on row {row['id']}")
        if value in reserved:
            raise ValueError(f"Duplicate existing {column}: {value}")
        reserved.add(value)

    for row in rows:
        if row[column] not in (None, ""):
            continue
        base = candidate(row)
        value = base[:limit].rstrip("-")
        suffix = f"-{row['id']}"
        attempt = 1
        while value in reserved:
            value = base[:limit - len(suffix)].rstrip("-") + suffix
            attempt += 1
            suffix = f"-{row['id']}-{attempt}"
        reserved.add(value)
        yield row["id"], value


def read_catalog(path, expected_kind):
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").split("\n") if line]
    ids = set()
    for row in rows:
        row_id = row["id"]
        if row.get("kind") != expected_kind or type(row_id) is not int or row_id <= 0 or row_id in ids:
            raise ValueError(f"Unexpected catalog row or duplicate ID in {path}: {row_id!r}")
        ids.add(row_id)
    return sorted(rows, key=lambda row: row["id"])


def read_media(path, episode_ids):
    media = {}
    with path.open(encoding="utf-8", newline="") as source:
        reader = csv.DictReader(source)
        if reader.fieldnames != ["id", "audio_url", "duration_seconds"]:
            raise ValueError("Expected CSV header: id,audio_url,duration_seconds")
        for row in reader:
            row_id = int(row["id"])
            url = row["audio_url"]
            duration = int(row["duration_seconds"])
            parsed = urlsplit(url)
            if row_id not in episode_ids or row_id in media:
                raise ValueError(f"Unknown or duplicate episode ID in media CSV: {row_id}")
            if (parsed.scheme not in ("http", "https") or not parsed.hostname
                    or len(url) > 2000 or any(char.isspace() or ord(char) < 32 for char in url)
                    or not 0 < duration <= 2_147_483_647):
                raise ValueError(f"Invalid media for episode {row_id}")
            media[row_id] = url, duration
    return media


def sql_text(value):
    # Hex encoding makes generated SQL independent of session escaping modes.
    return f"CONVERT(X'{value.encode('utf-8').hex()}' USING utf8mb4)"


def episode_candidate(row):
    title = re.sub(r"^\s*#\d+\s*[-–:]?\s*", "", row["title"])
    return f"ep-{row['number']}-{normalize(title)}".rstrip("-")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("categories", type=Path)
    parser.add_argument("episodes", type=Path)
    parser.add_argument("verified_media", type=Path)
    args = parser.parse_args()

    try:
        categories = read_catalog(args.categories, "category")
        episodes = read_catalog(args.episodes, "episode")
        keys = list(canonical_values(categories, "key", 50, lambda row: normalize(row["name"]) or f"category-{row['id']}"))
        slugs = list(canonical_values(episodes, "slug", 150, episode_candidate))
        media = read_media(args.verified_media, {row["id"] for row in episodes})
    except (OSError, ValueError, KeyError, TypeError) as error:
        parser.error(str(error))

    print("-- Generated from the reviewed catalog export and verified media CSV.")
    print("SET SESSION innodb_lock_wait_timeout = 5;")
    print("CREATE TEMPORARY TABLE CatalogVerifiedMedia (")
    print("    Id INT UNSIGNED PRIMARY KEY, AudioUrl VARCHAR(2000) NOT NULL, DurationSeconds INT NOT NULL")
    print(") CHARACTER SET utf8mb4;")
    statements = []
    for row_id, value in keys:
        statements.append(f"UPDATE Category SET `Key` = '{value}', UpdatedAt = UpdatedAt WHERE Id = {row_id} AND (`Key` IS NULL OR `Key` = '');")
    for row_id, value in slugs:
        statements.append(f"UPDATE Episode SET Slug = '{value}', UpdatedAt = UpdatedAt WHERE Id = {row_id} AND (Slug IS NULL OR Slug = '');")
    for row_id, (url, duration) in sorted(media.items()):
        statements.append(f"INSERT INTO CatalogVerifiedMedia VALUES ({row_id}, {sql_text(url)}, {duration});")
        statements.append(
            f"UPDATE Episode SET AudioUrl = COALESCE(NULLIF(AudioUrl, ''), {sql_text(url)}), "
            f"DurationSeconds = COALESCE(DurationSeconds, {duration}), UpdatedAt = UpdatedAt "
            f"WHERE Id = {row_id} AND (AudioUrl IS NULL OR AudioUrl = '' OR DurationSeconds IS NULL);"
        )
    for start in range(0, len(statements), 100):
        print("START TRANSACTION;")
        print("\n".join(statements[start:start + 100]))
        print("COMMIT;")


if __name__ == "__main__":
    main()
