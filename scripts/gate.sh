#!/usr/bin/env bash
# Runs every machine-load check (mod and Mac app) on the committed HEAD and ends with one PASSED line.
#   scripts/gate.sh             # everything
#   BASE=origin/main scripts/gate.sh   # also refuse test skips added since BASE
# Uncommitted changes are NOT tested: commit first, gate the exact commit you will merge.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
[ -z "$(git status --porcelain)" ] || echo "warning: uncommitted changes are NOT tested by this run" >&2
OUT=macos/build/gate
mkdir -p "$OUT"

echo "== mod: validate"
claude plugin validate .

echo "== mod: type check"
# The engine writes the mod's types only into a folder it has loaded; borrow the newest such copy.
if [ ! -f .claude-plugin/types/tsconfig.json ]; then
  types=$(ls -td "${ML_TYPES_DIR:-$HOME/.claude/dev-mods}"/*/machine-load/.claude-plugin/types 2>/dev/null | head -1)
  [ -n "$types" ] || { echo "no mod types found; set ML_TYPES_DIR" >&2; exit 1; }
  cp -R "$types" .claude-plugin/types
fi
npx -y -p typescript@5.8.3 tsc -p .

echo "== mod: tests"
claude plugin test .

echo "== feature coverage (macos/SYNC.md)"
python3 scripts/test_check_sync.py
python3 scripts/check_sync.py

if [ -n "${BASE:-}" ]; then
  echo "== no skipped tests added since $BASE"
  if git diff "$BASE"...HEAD -- tests macos | grep -E '^\+.*(test\.skip|test\.only|\.todo\(|XCTSkip|\.disabled\()'; then
    echo "skipped or focused tests added" >&2
    exit 1
  fi
fi

echo "== app: unit tests"
xcodebuild -project macos/MachineLoad.xcodeproj -scheme MachineLoad -derivedDataPath "$OUT/derived" test -quiet

echo "== app: UI tests (drives the real window in demo mode)"
xcodebuild -project macos/MachineLoad.xcodeproj -scheme MachineLoadUITests -derivedDataPath "$OUT/derived" test -quiet

echo "GATE PASSED  tree=$(git rev-parse 'HEAD^{tree}')  head=$(git rev-parse --short HEAD)"
