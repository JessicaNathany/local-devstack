"""Run the deferred migration on synthetic data only. No external connection options."""
import json
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

from assemble import assemble

ROOT = Path(__file__).resolve().parent
CATALOG = ROOT.parent / "001-public-episode-catalog"
GUESTS = ROOT.parent / "003-episode-guests"
sys.path.insert(0, str(GUESTS))
from rehearse import check, run_isolated
from review import reconcile
from stage import stage


def script(name):
    return (ROOT / name).read_text() + "\n"


def exercise(sql, dump):
    sql("mysql", "CREATE DATABASE rehearsal; CREATE DATABASE restored;")

    def run(commands, fail=False):
        return sql("rehearsal", commands, fail=fail)

    run("""
        CREATE TABLE Category (Id INT PRIMARY KEY, Name VARCHAR(50) NOT NULL,
            UpdatedAt DATETIME ON UPDATE CURRENT_TIMESTAMP);
        CREATE TABLE Episode (
            Id INT UNSIGNED PRIMARY KEY, Number INT NOT NULL, Title VARCHAR(250) NOT NULL,
            Description MEDIUMTEXT NOT NULL, Status VARCHAR(20) NOT NULL, PublishedAt DATETIME NOT NULL,
            CategoryId INT NOT NULL, UpdatedAt DATETIME ON UPDATE CURRENT_TIMESTAMP,
            FOREIGN KEY (CategoryId) REFERENCES Category(Id),
            FULLTEXT INDEX ft_episode_title_description (Title, Description));
        INSERT INTO Category (Id, Name) VALUES (1,'Café'), (2,'Cafe');
        INSERT INTO Episode (Id, Number, Title, Description, Status, PublishedAt, CategoryId)
        WITH RECURSIVE ids(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM ids WHERE n < 209)
        SELECT n, n+1, CONCAT('Episode ', n), 'Original', IF(n=117,'7','Published'), '2020-01-01', 1 FROM ids;
    """)
    check("117\t118\t7" in run(script("00-preflight.sql")), "unsupported status missing from preflight")
    guard = script("guard.sql")
    settings = """SET @expected_database='rehearsal', @expected_server_uuid=@@server_uuid,
        @expected_episodes=209, @writers_paused=1, @backup_verified=1, @defer_playback=1;"""
    run(settings + guard, fail=True)
    run("UPDATE Episode SET Status='draft', UpdatedAt=UpdatedAt WHERE Id=117;")
    for setting in ("@expected_database='other'", "@expected_server_uuid='other'", "@expected_episodes=208",
                    "@backup_verified=0", "@writers_paused=0"):
        run(settings + "SET " + setting + ";" + guard, fail=True)
    prefix = settings + guard

    def batch(phase, **inputs):
        with TemporaryDirectory() as folder:
            private = Path(folder)
            for name, content in {"settings": settings, **inputs}.items():
                (private / f"{name}.sql").write_text(content)
            return assemble(phase, private)

    snapshot = "SELECT Id,Number,Title,Description,Status,PublishedAt,CategoryId,UpdatedAt FROM Episode ORDER BY Id;"
    before = run(snapshot)
    sql("restored", dump("rehearsal"))
    check(sql("restored", snapshot) == before, "restore differs")
    print("Verified backup, invalid status, wrong target, count drift and pause guards")
    run(batch("expand"))

    def backfill(count=0):
        with TemporaryDirectory() as folder:
            work = Path(folder)
            categories, episodes, media = [work / name for name in ("categories", "episodes", "media.csv")]
            categories.write_text(run("SELECT JSON_OBJECT('kind','category','id',Id,'name',Name,'key',`Key`) FROM Category;"))
            episodes.write_text(run("SELECT JSON_OBJECT('kind','episode','id',Id,'number',Number,'title',Title,'slug',Slug) FROM Episode;"))
            media.write_text("id,audio_url,duration_seconds\n" + "".join(
                f"{n},https://example.test/{n}.mp3,{n+30}\n" for n in range(1, count + 1)))
            return subprocess.check_output([sys.executable, "-B", CATALOG / "prepare-backfill.py",
                                            categories, episodes, media], text=True)

    empty = backfill()
    run(batch("backfill", backfill=empty))
    run(batch("backfill", backfill=empty))
    check(run(script("playback-inventory.sql")).splitlines()[0] == "209\t0\t0\t209", "invented media")
    run(prefix + empty + (CATALOG / "03-enforce.sql").read_text(), fail=True)
    defer = script("02-defer-playback.sql")
    run(prefix + empty + "SET @defer_playback=0;" + defer, fail=True)
    for field, invalid in (("DurationSeconds", "0"), ("AudioUrl", "'invalid'"), ("Slug", "'123'"),
                           ("Slug", "'ep-3-episode-2'")):
        run(prefix + empty + f"START TRANSACTION; UPDATE Episode SET {field}={invalid} WHERE Id=1;" + defer,
            fail=True)
    run("UPDATE Episode SET AudioUrl='https://example.test/1.mp3',UpdatedAt=UpdatedAt WHERE Id=1;")
    run(batch("defer", backfill=empty))
    run("UPDATE Episode SET DurationSeconds=-1 WHERE Id=1;", fail=True)
    check(run("SELECT COUNT(DISTINCT `Key`) FROM Category;") == "2", "category collision")
    check(run("SELECT COUNT(DISTINCT Slug) FROM Episode;") == "209", "missing slug")
    print("Deferred playback without fixtures, preserved partial media and validated keys, slugs and durations")

    run(batch("versions"))
    run("UPDATE Episode SET GuestName='Fixture',UpdatedAt=UpdatedAt WHERE Id=1;")
    inventory = [json.loads(row) for row in run((GUESTS / "00-inventory.sql").read_text()).splitlines()]
    report = reconcile(inventory, {"profiles": {"one": {"name": "Fixture", "photo": None}},
        "episodes": {"1": {"source": inventory[0], "reviewer": "Fixture", "evidence": "Test", "guests": ["one"]}}})
    staged = stage(report)
    run(batch("guest-tables"))
    load = batch("import", stage=staged)
    check(run(load) == run(load), "identity map drift")
    run(batch("cutover", stage=staged), fail=True)
    approved = settings + "SET @readers_drained=1, @map_exported=1;"
    run(batch("verify"), fail=True)
    run("ALTER TABLE Episode ALTER CHECK CK_Episode_DurationSeconds_Positive NOT ENFORCED;")
    run(batch("cutover", stage=staged, settings=approved), fail=True)
    check(run("SELECT GuestName FROM Episode WHERE Id=1;") == "Fixture", "premature column removal")
    run("ALTER TABLE Episode ALTER CHECK CK_Episode_DurationSeconds_Positive ENFORCED;")
    run(batch("cutover", stage=staged, settings=approved))
    run(batch("verify"))
    check(run("SELECT * FROM EpisodeGuest;") == "1\t1\t0", "credit missing")
    check(run(snapshot) == before, "episode metadata drift")
    print("Verified repeat guest imports, guarded cutover, FULLTEXT, order and metadata")

    require = script("04-require-playback.sql")
    run(batch("require", backfill=backfill(1)), fail=True)
    check(run(script("playback-inventory.sql")).splitlines()[0] == "209\t1\t1\t208", "partial catch-up")
    complete = backfill(209)
    run(prefix + complete + "START TRANSACTION; UPDATE Episode SET DurationSeconds=1 WHERE Id=1;" + require, fail=True)
    run(batch("require", backfill=complete))
    check(run("SELECT COUNT(*) FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='Episode' "
              "AND COLUMN_NAME IN ('DurationSeconds','AudioUrl') AND IS_NULLABLE='NO';") == "2", "nullable media")
    check(run(snapshot) == before, "catch-up changed metadata")
    print("Blocked incomplete and mismatched manifests, then enforced verified media for all 209 rows")


if __name__ == "__main__":
    run_isolated(exercise)
