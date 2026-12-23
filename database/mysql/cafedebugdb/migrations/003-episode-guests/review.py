"""Review a frozen JSON-lines inventory against explicit editorial decisions."""
import argparse
import json
import os
from pathlib import Path
from urllib.parse import urlsplit


def reconcile(inventory, decisions):
    profiles = decisions["profiles"]
    episodes = decisions["episodes"]
    ids = {str(row["id"]) for row in inventory}
    if not ids or len(ids) != len(inventory) or episodes.keys() - ids:
        raise ValueError("Missing, duplicate or unexpected episode IDs")
    for ref, profile in profiles.items():
        name, photo = profile["name"], profile["photo"]
        if (not ref.isascii() or not ref.isidentifier() or len(ref) > 64 or not name.strip()
                or name != name.strip() or len(name) > 150):
            raise ValueError("Invalid identity or name")
        if photo is not None and (len(photo) > 2000 or urlsplit(photo).scheme not in ("http", "https")
                                  or not urlsplit(photo).hostname or any(c.isspace() for c in photo)):
            raise ValueError("Invalid photo")
    blocked, deferred, credits = [], [], {}
    candidates = {ref: [] for ref in profiles}
    for row in inventory:
        key = row["id"]
        decision = decisions["episodes"].get(str(key))
        if not decision:
            if row["name"] is not None or row["photo"] is not None:
                blocked.append(key)
            else:
                deferred.append(key)
            continue
        refs = decision.get("guests", [])
        excluded = decision.get("exclude", "").strip()
        if (decision["source"] != row or not decision["reviewer"].strip()
                or not isinstance(refs, list) or bool(refs) == bool(excluded)
                or len(set(refs)) != len(refs) or set(refs) - profiles.keys()
                or (refs and not decision.get("evidence", "").strip())):
            blocked.append(key)
            continue
        if refs:
            credits[str(key)] = refs
            for ref in refs:
                if row["photo"] and row["photo"] not in candidates[ref]:
                    candidates[ref].append(row["photo"])
    return dict(inventory=inventory, blocked=blocked, deferred=deferred, credits=credits,
                profiles=profiles, decisions=episodes, photoCandidates=candidates)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inventory", type=Path)
    parser.add_argument("decisions", type=Path)
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    rows = [json.loads(line) for line in args.inventory.read_text().splitlines()]
    report = reconcile(rows, json.loads(args.decisions.read_text()))
    os.umask(0o077)
    with args.report.open("x") as dest:
        json.dump(report, dest, ensure_ascii=False, indent=2)
    print(f"{len(rows)} episodes, {len(report['blocked'])} blocked, {len(report['deferred'])} deferred")
    raise SystemExit(bool(report["blocked"]))
