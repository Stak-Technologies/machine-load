#!/usr/bin/env python3
import pathlib
import shutil
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
HEAD = "| Feature | Mod (file) | Swift (file) | Mod tests | App tests | Status |\n| --- | --- | --- | --- | --- | --- |\n"


def run(rows):
    with tempfile.TemporaryDirectory() as root:
        base = pathlib.Path(root)
        (base / "scripts").mkdir()
        shutil.copy(HERE / "check_sync.py", base / "scripts")
        (base / "tests").mkdir()
        (base / "tests/a.test.ts").write_text("test('sorts rows', async () => {})\nfor (const x of [1]) test(`plot shows ${x}`, async () => {})\n")
        (base / "macos/MachineLoadTests").mkdir(parents=True)
        (base / "macos/MachineLoadTests/T.swift").write_text("@Test func sortsRows() {}\n")
        (base / "macos/SYNC.md").write_text("# Sync\n\n" + HEAD + rows)
        result = subprocess.run([sys.executable, base / "scripts/check_sync.py"], capture_output=True, text=True)
        return result.returncode, result.stdout


cases = [
    ("| Sort | `d.tsx` | `T.swift` | `sorts rows` | `sortsRows` | done |\n", 0, "PASSED"),
    ("| Plot | `r.tsx` | — | `plot shows` | — | n/a |\n", 0, "PASSED"),
    ("| Pop out | — | `App.swift` | — | `sortsRows` | done (Swift only) |\n", 0, "PASSED"),
    ("| Sort | `d.tsx` | `T.swift` | `sorts rows` | — | done |\n", 1, "no app tests listed"),
    ("| Sort | `d.tsx` | `T.swift` | `sorts columns` | `sortsRows` | done |\n", 1, "`sorts columns` does not exist"),
    ("| Sort | `d.tsx` | `T.swift` | `sorts rows` | `sortsRowz` | done |\n", 1, "`sortsRowz` does not exist"),
    ("| Sort | `d.tsx` | `T.swift` | `sorts rows` | `sortsRows` | planned |\n", 1, "not done"),
]
failed = 0
for rows, code, needle in cases:
    got_code, out = run(rows)
    if got_code != code or needle not in out:
        failed += 1
        print(f"FAIL: {rows.strip()}\n  expected exit {code} with '{needle}', got {got_code}:\n{out}")
print(f"check_sync self-test: {len(cases) - failed}/{len(cases)} passed")
sys.exit(1 if failed else 0)
