"""Assemble one reviewable batch offline. Never connect to a database."""
import argparse
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parent
CATALOG = ROOT.parent / "001-public-episode-catalog"
VERSION = ROOT.parent / "002-episode-version"
GUESTS = ROOT.parent / "003-episode-guests"

# Relative names are reviewed inputs kept outside the checkout.
PHASES = {
    "expand": (CATALOG / "01-expand.sql",),
    "backfill": ("backfill.sql", ROOT / "playback-inventory.sql"),
    "defer": ("backfill.sql", ROOT / "02-defer-playback.sql", ROOT / "playback-inventory.sql"),
    "versions": (VERSION / "01-expand.sql", VERSION / "02-verify.sql"),
    "guest-tables": (GUESTS / "01-guest.sql", GUESTS / "02-appearances.sql"),
    "import": ("stage.sql", GUESTS / "03-backfill.sql", GUESTS / "04-verify.sql"),
    "cutover": (ROOT / "03-check-catalog.sql", "stage.sql", GUESTS / "04-verify.sql", GUESTS / "05-cutover.sql"),
    "verify": (ROOT / "03-check-catalog.sql", ROOT / "03-after-cutover.sql", ROOT / "playback-inventory.sql"),
    "require": (ROOT / "03-after-cutover.sql", "backfill.sql", ROOT / "04-require-playback.sql",
                ROOT / "playback-inventory.sql"),
}


def assemble(phase, private):
    parts = []
    for filename in ("settings.sql", ROOT / "guard.sql", *PHASES[phase]):
        path = private / filename
        sql = path.read_text(encoding="utf-8").strip()
        if not sql:
            raise ValueError(f"Empty migration input: {path}")
        parts.append(sql)
    if phase == "import":
        parts.append("COMMIT;")
    return "\n".join(parts) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=PHASES)
    parser.add_argument("private", type=Path, help="Directory of reviewed inputs outside Git")
    args = parser.parse_args()
    os.umask(0o077)
    batch = assemble(args.phase, args.private)
    with (args.private / f"phase-{args.phase}.sql").open("x", encoding="utf-8") as output:
        output.write(batch)
