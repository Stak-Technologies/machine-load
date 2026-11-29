# Mod ↔ menu bar app sync

Every mod feature and its Swift counterpart. Update a row whenever either side changes; a row that is not `done` on both
sides is drift.

Status: `planned` · `done` · `n/a` (only makes sense on one side) · `mod-todo` (Swift has it, note sent to the mod's session)

Last mod commit checked: `3ba732d` (v0.1.5)

| Feature | Mod (file) | Swift (file) | Status |
| --- | --- | --- | --- |
| Shared file `machine-load-v2.json`, shape `{ snapshot, cpuSec }` | `hooks/register.tsx` | `Store.swift`, `Model.swift` | done |
| Chip / menu bar item: coloured dot + `Load N` | `register.tsx` `chip` | `MachineLoadApp.swift` | done |
| `verdict()` thresholds and words | `hooks/sample.ts` | `Logic.swift` | done |
| `formatLoad`, `pct` | `register.tsx` | `Logic.swift` | done |
| Panel header: load, verdict, slowdown; 5/15 min on their own dim line (v0.1.4) | `register.tsx` Pane | `PanelView.swift` | done |
| `explain(cores)`: static definition and what the core count means (v0.1.4) | `sample.ts` | `Logic.swift` | done |
| `slowdown()` in the header, verdict colour: "No slowdown" or "N% slower (a 5-min job takes M min)" (v0.1.5) | `sample.ts`, `register.tsx` | `Logic.swift`, `PanelView.swift` | done |
| CPU · GPU · Memory free · cores · running line | `register.tsx` Pane | `PanelView.swift` | done |
| Half-hour chart with dashed cores line | `register.tsx` `chart` | `ChartView.swift` | done |
| Small chart beside the ponytail band | `register.tsx` | — | n/a |
| Widget placement (number + word only) | `register.tsx` | — | n/a |
| "What is using it?" / "Hide details" toggle | `register.tsx` | `PanelView.swift` | done |
| Opening resets sort to CPU ↓, clears search (`openSorted`) | `hooks/state.ts` | `Store.swift` | done |
| "Measuring per-program use" when `cpuPct` null | `register.tsx` | `PanelView.swift` | done |
| Sortable columns Name / Running / CPU / Memory | `hooks/details.tsx` | `TableView.swift` | done |
| Stable row order (`arrange()`) | `sample.ts`, `details.tsx` | `Logic.swift`, `Lines.swift` | done |
| Sections, "Jobs in …", system collapsed by default | `details.tsx`, `state.ts` | `Lines.swift` | done |
| Expand all / Collapse all | `details.tsx` | `TableView.swift` | done |
| Search folding case/spaces/dashes (`matches()`) | `sample.ts` | `Logic.swift` | done |
| "Nothing running matches …" | `details.tsx` | `TableView.swift` | done |
| Docker drill-down (branch · step · owner, age, CPU, memory) | `details.tsx` | `Lines.swift` | done |
| `formatAge`, `formatMem` | `sample.ts`, `details.tsx` | `Logic.swift` | done |
| Footer note (CPU %, Docker, fan speed) | `register.tsx` | `PanelView.swift` | done |
| Demo data (`/load demo`) | `hooks/demo.ts` | `demo.json` (generated from demo.ts) | done |
| Sampling (`sample.ts`, `tick`) | `sample.ts`, `register.tsx` | — (v2 decision) | n/a |
| Keep open / pop-out window | — | `MachineLoadApp.swift` | done (Swift only) |
| Stale-table state ("last measured N s ago", > 30 s) | — | `Store.swift` | done (Swift only) |
| Live headline load from `getloadavg()` | — | `Store.swift` | done (Swift only) |
| Unique row IDs (container appears twice at the same depth) | `details.tsx` `${parent}/${c.key}` (b331931) | parent-path IDs | done |
| Quit button, no Dock icon | — | `MachineLoadApp.swift` | done (Swift only) |
| Refresh interval setting (5/10/30/60 s, default 10, shared and remembered in `~/.claude/state/machine-load-settings.json`; stale after max(30 s, 3 × interval)) | proposed to the mod session | `Settings` (Model.swift), `Store.refreshSeconds`, picker in PanelView | done in Swift; mod side pending |
