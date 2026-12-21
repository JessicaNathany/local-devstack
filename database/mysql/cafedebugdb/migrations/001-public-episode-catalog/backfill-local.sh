#!/usr/bin/env bash
set -euo pipefail

migration_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_dir="$(cd "$migration_dir/../../../../.." && pwd)"

usage() {
    echo "Usage: $(basename "$0") --seed-audio | --media-csv FILE"
    echo "Run after 01-expand.sql, with the local MySQL container running."
    echo "Use --seed-audio only for disposable local seed episodes."
}

case "${1:-}" in
    --help|-h) usage; exit 0 ;;
    --seed-audio) [[ $# == 1 ]] || { usage >&2; exit 2; } ;;
    --media-csv) [[ $# == 2 && -f "$2" ]] || { usage >&2; exit 2; } ;;
    *) usage >&2; exit 2 ;;
esac

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
media_csv="$work/media.csv"
if [[ "$1" == --media-csv ]]; then
    cp "$2" "$media_csv"
fi

cd "$repo_dir"

db() {
    docker compose exec -T cafedebugdb sh -c \
        'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" exec mysql -uroot --default-character-set=utf8mb4 --batch --skip-column-names --raw cafedebug-mysql-local "$@"' mysql "$@"
}

db > "$work/categories.jsonl" <<'SQL'
SELECT JSON_OBJECT('kind','category','id',Id,'name',Name,'key',`Key`)
FROM Category ORDER BY Id;
SQL

db > "$work/episodes.jsonl" <<'SQL'
SELECT JSON_OBJECT('kind','episode','id',Id,'number',Number,'title',Title,'slug',Slug)
FROM Episode ORDER BY Id;
SQL

if [[ "$1" == --seed-audio ]]; then
    printf '%s\n' 'id,audio_url,duration_seconds' > "$media_csv"
    db >> "$media_csv" <<'SQL'
SELECT CONCAT_WS(',', Id,
    'https://interactive-examples.mdn.mozilla.net/media/cc0-audio/t-rex-roar.mp3', 2)
FROM Episode ORDER BY Id;
SQL
fi

python3 "$migration_dir/prepare-backfill.py" \
    "$work/categories.jsonl" "$work/episodes.jsonl" "$media_csv" > "$work/backfill.sql"
sed 's/ALGORITHM=INPLACE, LOCK=NONE/ALGORITHM=COPY, LOCK=SHARED/g' \
    "$migration_dir/03-enforce.sql" > "$work/enforce.sql"

docker compose stop cafedebug-api
cat "$work/backfill.sql" "$work/enforce.sql" | db
echo "Local catalog migration complete. Run ./devstack -up to start the API."
