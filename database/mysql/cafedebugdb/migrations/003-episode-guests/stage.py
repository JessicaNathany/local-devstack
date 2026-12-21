"""Emit temporary MySQL staging rows only after rechecking the protected report."""
import json
import sys
from pathlib import Path

from review import reconcile


def literal(value):
    return "NULL" if value is None else "CONVERT(X'" + value.encode().hex() + "' USING utf8mb4)"


def stage(report):
    reviewed = reconcile(report["inventory"], {"profiles": report["profiles"], "episodes": report["decisions"]})
    if reviewed != report or report["blocked"]:
        raise ValueError("Unresolved or altered review report")
    approved_refs = {ref for panel in report["credits"].values() for ref in panel}
    if approved_refs != report["profiles"].keys():
        raise ValueError("Every imported profile needs an approved credit")
    statements = ["""
CREATE TEMPORARY TABLE ApprovedSource (
    Id INT UNSIGNED PRIMARY KEY, LegacyName TEXT, Photo TEXT, Status TEXT, Description MEDIUMTEXT);
CREATE TEMPORARY TABLE ApprovedProfile (
    Ref VARBINARY(64) PRIMARY KEY, Name VARCHAR(150) NOT NULL, Photo VARCHAR(2000));
CREATE TEMPORARY TABLE ApprovedCredit (
    EpisodeId INT UNSIGNED, Ref VARBINARY(64), PositionIndex INT,
    PRIMARY KEY(EpisodeId, Ref), UNIQUE(EpisodeId, PositionIndex));
CREATE TEMPORARY TABLE ReviewGate (Passed INT NOT NULL CHECK (Passed = 1));
"""]
    for row in report["inventory"]:
        if type(row["id"]) is not int or row["id"] <= 0:
            raise ValueError("Invalid episode ID")
        data = ", ".join(literal(row[field]) for field in ("name", "photo", "status", "description"))
        statements.append(f"INSERT INTO ApprovedSource VALUES ({row['id']},{data});")
        for pos, ref in enumerate(report["credits"].get(str(row["id"]), [])):
            statements.append(f"INSERT INTO ApprovedCredit VALUES ({row['id']},{literal(ref)},{pos});")
    for ref, profile in report["profiles"].items():
        statements.append(f"INSERT INTO ApprovedProfile VALUES "
                          f"({literal(ref)},{literal(profile['name'])},{literal(profile['photo'])});")
    return "\n".join(statements) + "\n"


if __name__ == "__main__":
    print(stage(json.loads(Path(sys.argv[1]).read_text())))
