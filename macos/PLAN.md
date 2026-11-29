# machine-load for the menu bar: plan

Status: **approved 2026-11-29; v1 built.** See README.md to build and run.

## What it is

A small native Mac app that lives in the menu bar and shows the same thing the Claude Code mod shows: the load
number with a coloured dot, and on click a panel with the plain-English explanation, the half-hour chart and the
"What is using it?" table. It exists because a mod cannot open its own window, and the table is the part people
actually use.

v1 reads the file the mod already writes every 10 seconds (`~/.claude/state/machine-load-v2.json`) for everything
except the headline numbers. The load number, 5/15-min loads, dot and explanation come straight from the Mac
(`getloadavg()` and the core count, about 10 lines), so the menu bar stays live even with Claude closed. The table and
chart still need at least one Claude Code session with the mod open.

## Where it lives

```
macos/
  PLAN.md, SYNC.md
  project.yml                     xcodegen spec; the generated MachineLoad.xcodeproj is committed too, so nobody needs xcodegen
  MachineLoad/
    MachineLoadApp.swift          MenuBarExtra (.window style) + a Window scene for "keep open"
    Model.swift                   Codable copy of types/index.d.ts (Snapshot, Section, Group, ProcRow, ContainerRow)
    Logic.swift                   ports of verdict, explain, formatAge, formatLoad, formatMem, matches, arrange
    Lines.swift                   port of details.tsx's row building (sections → flat indented rows)
    Store.swift                   reads the shared file every 5 s, staleness, demo switch, view state
    PanelView.swift, TableView.swift, ChartView.swift
    demo.json                     generated from hooks/demo.ts by a one-off script; bundled as the app's demo data
  MachineLoadTests/
    LogicTests.swift, LinesTests.swift, DecodeTests.swift
    (tests decode the same demo.json; no real file is ever committed)
```

No changes to `hooks/`, `types/`, `.claude-plugin/` or `tests/`.

## Feature by feature (1:1 with the mod)

| Mod | Swift | Notes |
| --- | --- | --- |
| Chip: `●` + `Load 7.2` | `MenuBarExtra` label | Menu bar labels drop SwiftUI colours, so the dot is drawn as a small non-template `NSImage`. |
| `verdict()` Calm/Busy/Overloaded | `Logic.verdict` | < 0.7× cores green, < 1.5× orange, else red. Same thresholds. |
| Panel header: load, word, 5/15 min | `PanelView` | `formatLoad`: one decimal, none at ≥ 100. |
| `explain()` sentence | `Logic.explain` | Same wording, tested string for string. |
| CPU · GPU · Memory free · cores · running line | `PanelView` | `…` when a figure is missing. |
| Half-hour chart, dashed "N cores = full" line | `ChartView` (Swift Charts `LineMark` + dashed `RuleMark`) | Same y-scale: `max(cores × 1.2, highest load) × 1.05`. |
| "What is using it?" / "Hide details" | button in panel | Opening resets sort to CPU ↓ and clears search (`openSorted`). |
| "Measuring per-program use…" when `cpuPct` is null | same text | |
| Table: Name / Running / CPU / Memory, click to sort | SwiftUI `Table` with a `sortOrder` binding | First click on a number column sorts ↓, on Name ↑; clicking again flips. |
| Stable row order between refreshes (`arrange()`) | `Logic.arrange` | Rows re-sort only on a header click; new rows go to the end. |
| Sections: Claude sessions / Detached jobs / Mac apps and system | flat indented rows, `▸ ▾` toggles | System collapsed by default; "Jobs in …" titles for detached groups. |
| Expand all / Collapse all | toolbar button | Same rule for "all open" as the mod. |
| Search (case, spaces, dashes ignored) | `Logic.matches` | Searching opens everything, like the mod. "Nothing running matches …" when empty. |
| Docker drill-down | container rows under the Docker VM row and under the owning session | Shows branch · step · "from <session>" or "in Docker", running time, CPU, memory. |
| Footer note on CPU %, Docker, fan speed | same text | |
| `/load demo` | "Demo data" toggle in the panel | Same made-up snapshot, as JSON generated from `demo.ts`. |
| — (Swift only) | "Keep open" button | Opens the same view in a normal window you can move and resize. |
| — (Swift only) | Stale-table state | File missing or older than 30 s: table greyed with "Table last measured N s ago (needs a Claude session with the mod open)". Not "no session is measuring": under heavy load the mod skips writes, so that would be false. |
| — (Swift only) | Quit button, no Dock icon (`LSUIElement`) | A window-style menu bar app has no menu, so Quit must be in the panel. |

Row IDs use the parent path, not the mod's `key + depth`: the same container appears under its session and under the
Docker VM row at the same depth, which gives duplicate IDs (SwiftUI's `Table` misbehaves on those; a note goes to the
mod's session too, since React keys collide the same way).

The table is built the way the mod builds it: the sections are flattened into one list of indented rows, and SwiftUI's
`Table` only draws them and reports header clicks. I chose that over SwiftUI's built-in tree table because the mod's
rules (stable order, search opening everything, expand all) live in that flattening step, and a straight port keeps the
two in step and is easy to test.

## Privacy

The app only reads the shared file, which already holds labels, session names, folders and branches, never command
lines or environment values. The only other source is `getloadavg()`. Demo mode shows only made-up data. Tests use
the demo JSON, never a real file: group keys inside the real file hold full folder paths (`/Users/...`), which a
by-eye scrub would miss in a public repo.

## Tests (Swift Testing, `xcodebuild test`)

- `verdict`, `explain`, `formatAge`, `formatLoad`, `formatMem`: the boundary cases (0.69×/0.7×, 1.49×/1.5×, load ≥ 100,
  ages at 59 s / 60 s / 1 h / 1 day), and 7.25 → "7.3" (JavaScript rounds that half up, Swift's `%.1f` does not, so
  rounding is explicit).
- `matches`: `billing api` finds `billing-api-worktree`; empty query matches everything; all words must hit.
- `arrange`: keeps previous order, appends new rows, full re-sort on a header click.
- Row building: demo snapshot gives the expected rows for default view, collapsed system, search, expand all.
- Decoding: the demo JSON decodes; a file with the old shape (no `sections` array) is treated as "no data", like the
  mod. `cpuSec` (about 1,000 entries, sampler-only) is not decoded.

Where the mod has a test with fixed inputs and outputs, the Swift test uses the same inputs so the two can be compared.

## Keeping the mod and the app in sync

`macos/SYNC.md` lists every mod feature with its Swift counterpart and status. The mod's session sends update notes;
each one gets applied here and ticked off in SYNC.md. Anything the Swift side adds that the mod should have too goes back
as a note, never as an edit to the mod's files. A change to the JSON shape is proposed to the mod's session first.

## v2: should the app measure on its own?

**Recommendation: not yet.** The live headline numbers (above) already cover the "Claude is closed" case for the menu
bar. Do the full port only if, after using v1, you miss the table with Claude closed; then do it as a joint change.

- How: port `sample.ts` to Swift (it calls `ps`, `sysctl`, `ioreg`, `memory_pressure`, `lsof`, `docker`, all of which a
  non-sandboxed app can run), and have the app join the existing "one sampler writes, everyone reads" rule: if the file
  is fresher than 9 s it reads it, otherwise it measures and writes it the same atomic way.
- Cost: two copies of the attribution rules (TypeScript and Swift) that must agree, or sessions would flip between
  owners depending on who measured last. That needs shared test cases (same raw `ps`/docker text in, same snapshot out)
  run on both sides.
- It would also copy the privacy-sensitive part (reading process arguments and `CLAUDE_PID` from environments) into a
  second codebase.
- Side effect of the half-step already in v1: the app's number can differ from the mod's chip by a tenth, since the
  mod's is up to 10 s old.

## Technical notes

- macOS 14 or newer. App Sandbox off (it must read `~/.claude`).
- The file is re-read every 5 s by polling. A file watcher would keep watching the old file after the mod's
  write-then-rename and silently stop.
- `project.yml` is the source of the Xcode project; never edit the project in Xcode, or the next regenerate drops it.
- "Keep open" brings the app to the front, or the window would open behind other apps.

## Decisions for Michael (each with a recommendation)

1. **Approve the plan as written?** Recommended: yes.
2. **Live headline numbers from the Mac itself in v1** (so the menu bar works with Claude closed)? Recommended: yes.
3. **Full independent measuring (v2)?** Recommended: not now; revisit after using v1.

## Out of scope for v1

Signing, notarizing, a release, auto-update, launch at login, a Homebrew cask, an App Store build (the app needs to read
`~/.claude`, which the App Store sandbox forbids). None happens without Michael's yes.
