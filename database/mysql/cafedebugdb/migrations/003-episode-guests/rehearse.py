"""Check local seeds and synthetic guest fixtures in a new, network-isolated MySQL container."""
import json
import os
import re
import secrets
import subprocess
import time
from pathlib import Path

from review import reconcile
from stage import literal, stage

ROOT = Path(__file__).resolve().parent


def file(name):
    return (ROOT / name).read_text()


def check(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def verify_seed(sql):
    sql("fresh", "START TRANSACTION;\n" + file("../../cafedebug-mysql-insert.sql") + "\nCOMMIT;")
    invalid = sql("fresh", """SELECT COUNT(*) FROM Episode
        WHERE BINARY LOWER(Status) NOT IN ('draft','scheduled','published','archived')
           OR Slug = '' OR AudioUrl = '' OR DurationSeconds <= 0 OR Version <> 1;""")
    check(invalid == "0", "invalid status, slug, playback or version in episode seeds")
    status = sql("fresh", """SELECT Status FROM Episode
        WHERE Slug='ep-118-desenvolvimento-seguro' AND Number=118 AND PublishedAt='2023-03-13 07:10:00';""")
    check(status == "published", "expected the published Desenvolvimento Seguro episode")
    print("Verified fresh catalog seeds, including the published Desenvolvimento Seguro episode")


def rehearse(sql, dump):
    schema = file("../../cafedebug-mysql-create-table.sql")
    sql("mysql", "CREATE DATABASE fresh; CREATE DATABASE legacy;")
    sql("fresh", schema)
    verify_seed(sql)
    columns = """SELECT COLUMN_NAME FROM information_schema.COLUMNS
                 WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='Episode'
                 AND COLUMN_NAME IN ('GuestName','GuestAvatarUrl');"""
    check(not sql("fresh", columns), "fresh catalog still contains singular guest columns")

    legacy = schema[:schema.index("CREATE TABLE IF NOT EXISTS Guest (")] + schema[
        schema.index("CREATE TABLE IF NOT EXISTS Episode ("):schema.index("CREATE TABLE IF NOT EXISTS EpisodeGuest (")]
    legacy = legacy.replace("`Version` BIGINT NOT NULL DEFAULT 1,",
                            "GuestName VARCHAR(150) NULL, GuestAvatarUrl VARCHAR(2000) NULL,")
    sql("legacy", legacy + "INSERT INTO Category (Name, `Key`) VALUES ('Fixture','fixture');")
    decisions = json.loads(file("synthetic.json"))
    sources = [r["source"] for r in decisions["episodes"].values()]
    sources.append(dict(id=21, status="Published", name=None, photo=None, description="Deferred"))
    for row in sources:
        key = row["id"]
        sql("legacy", f"""INSERT INTO Episode
            (Id,Slug,Title,Description,ShortDescription,Url,AudioUrl,ImageUrl,DurationSeconds,
             GuestName,GuestAvatarUrl,Status,PublishedAt,CategoryId,`View`,`Like`)
            VALUES ({key},'ep-{key}','Interview {key}',{literal(row['description'])},'Summary',
             'link','audio','art',300,{literal(row['name'])},{literal(row['photo'])},
             {literal(row['status'])},'2020-01-01',1,88,55);""")
    metadata = """SELECT Id, Slug, Title, Description, ShortDescription, Url, AudioUrl, ImageUrl,
        DurationSeconds, PublishedAt, Tags, CreatedAt, UpdatedAt, Status, Number, CategoryId,
        `View`, `Like`, CreatedBy, UpdatedBy FROM Episode ORDER BY Id;"""
    before = sql("legacy", metadata)
    backup = dump("legacy")
    sql("mysql", "CREATE DATABASE restored;")
    sql("restored", backup)
    check(sql("restored", metadata) == before, "restore differs before expansion")
    check(sql("restored", file("00-inventory.sql")) == sql("legacy", file("00-inventory.sql")), "restore lost credits")
    inventory = [json.loads(line) for line in sql("legacy", file("00-inventory.sql")).splitlines()]
    report = reconcile(inventory, decisions)
    check(not report["blocked"] and report["deferred"] == [21], "inventory discrepancy")
    sql("legacy", file("../002-episode-version/01-expand.sql") + file("01-guest.sql") + file("02-appearances.sql"))
    staged = stage(report)
    backfill = staged + file("03-backfill.sql") + file("04-verify.sql") + "COMMIT;"
    saved = """SELECT * FROM Guest ORDER BY Id; SELECT * FROM EpisodeGuest ORDER BY EpisodeId,DisplayOrder;
               SELECT * FROM GuestImport ORDER BY Id;"""
    sql("legacy", backfill)
    first = sql("legacy", saved)
    sql("legacy", backfill)
    check(first == sql("legacy", saved), "replay changed the approved mapping")
    check(before == sql("legacy", metadata), "episode metadata changed")
    print("Two backfills reproduce the same IDs, order, versions and metadata")
    verify = file("04-verify.sql")
    drop = file("05-cutover.sql")
    approvals = "SET @backup_verified=1, @writers_paused=1, @readers_drained=1, @map_exported=1;"
    for missing in ("backup_verified", "writers_paused", "readers_drained", "map_exported"):
        sql("legacy", staged + verify + approvals + f"SET @{missing}=0;" + drop, fail=True)
        check(len(sql("legacy", columns).splitlines()) == 2, "premature drop")
    for change in ("UPDATE Episode SET GuestName='drift' WHERE Id=14;",
                   "DELETE FROM EpisodeGuest WHERE EpisodeId=14;",
                   "UPDATE Guest SET Name='drift';"):
        sql("legacy", staged + "START TRANSACTION;" + change + verify + approvals + drop, fail=True)
    check(sql("legacy", saved) == first, "drift injection did not roll back")
    for statement, error in [
        ("INSERT INTO EpisodeGuest VALUES (14, 99999, 6);", "ERROR 1452"),
        ("DELETE FROM Guest WHERE Id=1;", "ERROR 1451"),
        ("INSERT INTO EpisodeGuest SELECT 14, Id, 0 FROM GuestImport WHERE Ref='ana2';", "ERROR 1062"),
        ("INSERT INTO EpisodeGuest SELECT 14, Id, 4 FROM GuestImport WHERE Ref='ana';", "ERROR 1062"),
    ]:
        sql("legacy", statement, fail=error)
    sql("legacy", staged + verify + "SET @backup_verified=0;" + drop, fail="check constraint", force=True)
    check(len(sql("legacy", columns).splitlines()) == 2, "a client continuing on error bypassed backup checks")
    start = time.monotonic()
    result = sql("legacy", staged + verify + approvals + drop)
    print("ALTER elapsed in microseconds:", result.splitlines()[-1])
    print(f"Verified cutover including client startup: {time.monotonic() - start:.3f}s")
    check(not sql("legacy", columns), "singular columns remain")
    check(before == sql("legacy", metadata), "table copy lost episode data")
    for table in ("Episode", "Guest", "EpisodeGuest"):
        def definition(db):
            return re.sub(r" AUTO_INCREMENT=\d+", "", sql(db, f"SHOW CREATE TABLE {table};"))
        check(definition("fresh") == definition("legacy"), "schema differs for " + table)
    check("FULLTEXT KEY" in sql("legacy", "SHOW CREATE TABLE Episode;"), "missing FULLTEXT")
    print("Fresh and converted definitions match, including FULLTEXT and foreign keys")
    sql("legacy", """START TRANSACTION;
        INSERT INTO Guest (Name) VALUES ('New participant');
        INSERT INTO EpisodeGuest VALUES (21,LAST_INSERT_ID(),0),(21,1,1);
        UPDATE Episode SET Title='Recovered panel', `Version`=2 WHERE Id=21;
        COMMIT;""")
    preserved = dump("legacy")
    final = """SELECT * FROM Episode ORDER BY Id; SELECT * FROM Guest ORDER BY Id;
               SELECT * FROM EpisodeGuest ORDER BY EpisodeId,DisplayOrder;"""
    expected = sql("legacy", final)
    sql("mysql", "CREATE DATABASE protected_copy;")
    sql("protected_copy", preserved)
    check(sql("protected_copy", final) == expected, "post-backup preservation failed")
    sql("restored", file("../002-episode-version/01-expand.sql") + file("01-guest.sql") + file("02-appearances.sql"))
    sql("restored", backfill)
    check(sql("restored", saved) == first, "restored mapping differs")
    sql("restored", staged + verify + approvals + drop)
    # The fixture has exactly one new guest and one changed episode. Reconcile only these reviewed differences.
    sql("restored", """START TRANSACTION;
        INSERT INTO Guest SELECT p.* FROM protected_copy.Guest p LEFT JOIN Guest g ON g.Id=p.Id
            WHERE g.Id IS NULL;
        INSERT INTO EpisodeGuest SELECT * FROM protected_copy.EpisodeGuest WHERE EpisodeId=21;
        UPDATE Episode e JOIN protected_copy.Episode p USING (Id)
            SET e.Title=p.Title, e.`Version`=p.`Version`, e.UpdatedAt=p.UpdatedAt WHERE e.Id=21;
        COMMIT;""")
    check(sql("restored", final) == expected, "post-backup edits diverged")
    print("Restored legacy backup and reconciled both new credits, version and profile")

def run_isolated(scenario):
    env = dict(os.environ, MYSQL_ROOT_PASSWORD=secrets.token_hex(24))
    container = subprocess.check_output(
        ["docker", "run", "--rm", "-d", "--network", "none", "-e", "MYSQL_ROOT_PASSWORD", "mysql:8.0"],
        env=env, text=True).strip()
    try:
        def sql(database, commands, fail=False, force=False):
            result = subprocess.run(["docker", "exec", "-i", container, "sh", "-c",
                'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot --protocol=TCP -h127.0.0.1 '
                '--default-character-set=utf8mb4 -NBr "$1" ${2:+"$2"}', "fixture", database, "--force" if force else ""],
                input=commands, text=True, capture_output=True)
            if fail:
                expected = "check constraint" if fail is True else fail
                check((force or result.returncode != 0) and expected.lower() in result.stderr.lower(),
                      "expected a blocked operation: " + result.stderr)
            else:
                check(result.returncode == 0, result.stderr)
            return result.stdout.strip()

        for _ in range(60):
            try:
                print(sql("mysql", "SELECT VERSION(), @@sql_mode, @@collation_database;"))
                break
            except RuntimeError:
                time.sleep(1)
        else:
            raise RuntimeError("MySQL readiness timed out")
        def dump(database):
            return subprocess.check_output(["docker", "exec", container, "sh", "-c",
                'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction '
                '--set-gtid-purged=OFF --no-tablespaces "$1"', "fixture", database], text=True)

        scenario(sql, dump)
    finally:
        subprocess.run(["docker", "rm", "-f", container], check=True, stdout=subprocess.DEVNULL)


if __name__ == "__main__":
    run_isolated(rehearse)
