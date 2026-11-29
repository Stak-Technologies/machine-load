# Mod ↔ menu bar app sync

Every mod feature and its Swift counterpart. Update a row whenever either side changes; a row that is not `done` on both
sides is drift.

Status: `planned` · `done` · `n/a` (only makes sense on one side) · `mod-todo` (Swift has it, note sent to the mod's session)

Last mod commit checked: `b331931` (v0.1.2)

| Feature | Mod (file) | Swift (file) | Status |
| --- | --- | --- | --- |
| Shared file `machine-load-v2.json`, shape `{ snapshot, cpuSec }` | `hooks/register.tsx` | `Store.swift`, `Model.swift` | planned |
| Chip / menu bar item: coloured dot + `Load N` | `register.tsx` `chip` | `MachineLoadApp.swift` | planned |
| `verdict()` thresholds and words | `hooks/sample.ts` | `Logic.swift` | planned |
| `formatLoad`, `pct` | `register.tsx` | `Logic.swift` | planned |
| Panel header: load, verdict, 5/15 min | `register.tsx` Pane | `PanelView.swift` | planned |
| `explain()` sentence | `sample.ts` | `Logic.swift` | planned |
| CPU · GPU · Memory free · cores · running line | `register.tsx` Pane | `PanelView.swift` | planned |
| Half-hour chart with dashed cores line | `register.tsx` `chart` | `ChartView.swift` | planned |
| Small chart beside the ponytail band | `register.tsx` | — | n/a |
| Widget placement (number + word only) | `register.tsx` | — | n/a |
| "What is using it?" / "Hide details" toggle | `register.tsx` | `PanelView.swift` | planned |
| Opening resets sort to CPU ↓, clears search (`openSorted`) | `hooks/state.ts` | `Store.swift` | planned |
| "Measuring per-program use" when `cpuPct` null | `register.tsx` | `PanelView.swift` | planned |
| Sortable columns Name / Running / CPU / Memory | `hooks/details.tsx` | `TableView.swift` | planned |
| Stable row order (`arrange()`) | `sample.ts`, `details.tsx` | `Logic.swift`, `Lines.swift` | planned |
| Sections, "Jobs in …", system collapsed by default | `details.tsx`, `state.ts` | `Lines.swift` | planned |
| Expand all / Collapse all | `details.tsx` | `TableView.swift` | planned |
| Search folding case/spaces/dashes (`matches()`) | `sample.ts` | `Logic.swift` | planned |
| "Nothing running matches …" | `details.tsx` | `TableView.swift` | planned |
| Docker drill-down (branch · step · owner, age, CPU, memory) | `details.tsx` | `Lines.swift` | planned |
| `formatAge`, `formatMem` | `sample.ts`, `details.tsx` | `Logic.swift` | planned |
| Footer note (CPU %, Docker, fan speed) | `register.tsx` | `PanelView.swift` | planned |
| Demo data (`/load demo`) | `hooks/demo.ts` | `demo.json` (generated from demo.ts) | planned |
| Sampling (`sample.ts`, `tick`) | `sample.ts`, `register.tsx` | — (v2 decision) | n/a |
| Keep open / pop-out window | — | `MachineLoadApp.swift` | planned (Swift only) |
| Stale-table state ("last measured N s ago", > 30 s) | — | `Store.swift` | planned (Swift only) |
| Live headline load from `getloadavg()` | — | `Store.swift` | planned (Swift only) |
| Unique row IDs (container appears twice at the same depth) | `details.tsx` `${parent}/${c.key}` (b331931) | parent-path IDs | planned (mod done) |
| Quit button, no Dock icon | — | `MachineLoadApp.swift` | planned (Swift only) |
