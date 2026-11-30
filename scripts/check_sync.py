#!/usr/bin/env python3
"""Fails unless every feature row in macos/SYNC.md names tests that exist, on each side that has the feature."""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
NONE = {"", "—", "-"}


def cells(line):
    return [c.strip() for c in line.strip().strip("|").split("|")]


def names(cell):
    return re.findall(r"`([^`]+)`", cell)


def main():
    lines = (ROOT / "macos/SYNC.md").read_text().splitlines()
    header_at = next(i for i, l in enumerate(lines) if l.startswith("| Feature"))
    header = cells(lines[header_at])
    need = ["Feature", "Mod (file)", "Swift (file)", "Mod tests", "App tests", "Status"]
    missing = [c for c in need if c not in header]
    if missing:
        print(f"SYNC.md is missing columns: {', '.join(missing)}")
        return 1
    col = {name: header.index(name) for name in need}

    mod_source = "\n".join(p.read_text() for p in (ROOT / "tests").glob("*.ts*"))
    swift_source = "\n".join(p.read_text() for p in (ROOT / "macos").glob("MachineLoad*Tests/**/*.swift"))
    exists = {
        "Mod tests": lambda n: f"'{n}'" in mod_source or f"`{n}" in mod_source or f'"{n}"' in mod_source,
        "App tests": lambda n: re.search(rf"\bfunc {re.escape(n)}\s*\(", swift_source) is not None,
    }
    file_col = {"Mod tests": "Mod (file)", "App tests": "Swift (file)"}

    problems = []
    rows = 0
    for line in lines[header_at + 2:]:
        if not line.startswith("|"):
            break
        row = cells(line)
        rows += 1
        feature, status = row[col["Feature"]], row[col["Status"]]
        for side in ("Mod tests", "App tests"):
            has_feature = row[col[file_col[side]]] not in NONE and status != "n/a"
            listed = names(row[col[side]])
            if has_feature and not listed:
                problems.append(f"{feature[:70]}: no {side.lower()} listed")
            for n in listed:
                if not exists[side](n):
                    problems.append(f"{feature[:70]}: {side.lower()[:-1]} `{n}` does not exist")
        if status not in ("done", "n/a") and not status.startswith("done"):
            problems.append(f"{feature[:70]}: status is '{status}', not done")

    for p in problems:
        print(p)
    print(f"SYNC CHECK {'FAILED' if problems else 'PASSED'}  features={rows}  problems={len(problems)}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
