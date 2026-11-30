# Mod ↔ menu bar app sync

Every mod feature and its Swift counterpart. Update a row whenever either side changes; a row that is not `done` on both
sides is drift.

Test columns name the exact tests: the mod's `test('…')` titles and the app's Swift `func` names (unit tests in
`MachineLoadTests`, UI tests in `MachineLoadUITests/PanelUITests.swift`). `scripts/check_sync.py` fails a row whose named
test does not exist.

Status: `planned` · `done` · `n/a` (only makes sense on one side) · `mod-todo` (Swift has it, note sent to the mod's session)

Last mod commit checked: `9d2fab2` (v0.1.14)

| Feature | Mod (file) | Swift (file) | Mod tests | App tests | Status |
| --- | --- | --- | --- | --- | --- |
| Shared file `machine-load-v2.json`, shape `{ snapshot, cpuSec }` | `hooks/register.tsx` | `Store.swift`, `Model.swift` | `cpu comes from the time delta and work is credited to its session`, `a timed-out sysctl or ps is not a sample, so load never drops to 0` | `decodesDemoAndRejectsOldShape`, `testDemoToggleSwitchesBetweenDemoAndSharedFile` | done |
| Chip / menu bar item: coloured dot + `Load N` | `register.tsx` `chip` | `MachineLoadApp.swift` | `the chip opens the pane`, `the chip shares one line with another mod row` | `verdictThresholds`, `testMenuBarItemOpensThePanelAndPopOutOpensAWindow` | done |
| `verdict()` thresholds and words | `hooks/sample.ts` | `Logic.swift` | `the header shows the load, its verdict, the slowdown and the 5 and 15 minute averages`, `a calm Mac says No slowdown and has no example line` | `verdictThresholds`, `testHeaderShowsLoadVerdictSlowdownAndAverages` | done |
| `formatLoad`, `pct` | `register.tsx` | `Logic.swift` | `the header shows the load, its verdict, the slowdown and the 5 and 15 minute averages` | `roundingMatchesJavaScript`, `testHeaderShowsLoadVerdictSlowdownAndAverages` | done |
| Panel header: load, verdict, slowdown; 5/15 min on their own dim line (v0.1.4) | `register.tsx` Pane | `PanelView.swift` | `the header shows the load, its verdict, the slowdown and the 5 and 15 minute averages` | `explainAndSlowdownWording`, `testHeaderShowsLoadVerdictSlowdownAndAverages` | done |
| `explain(cores)`: static definition and what the core count means (v0.1.4) | `sample.ts` | `Logic.swift` | `cpu comes from the time delta and work is credited to its session` | `explainAndSlowdownWording`, `testHeaderShowsLoadVerdictSlowdownAndAverages` | done |
| `slowdown()` → headline + optional example, verdict colour: "No slowdown" or "N% slower" in the header row; "(a 5-min job takes M min)" on its own dim line below (v0.1.9, 6aa5a5d), only when overloaded (v0.1.5, badd104) | `sample.ts`, `register.tsx` | `Logic.swift`, `PanelView.swift` | `the header shows the load, its verdict, the slowdown and the 5 and 15 minute averages`, `a calm Mac says No slowdown and has no example line` | `explainAndSlowdownWording`, `testHeaderShowsLoadVerdictSlowdownAndAverages` | done |
| CPU · GPU · Memory free · cores · running line | `register.tsx` Pane | `PanelView.swift` | `the header shows the load, its verdict, the slowdown and the 5 and 15 minute averages` | `roundingMatchesJavaScript`, `testHeaderShowsLoadVerdictSlowdownAndAverages` | done |
| Half-hour chart with dashed cores line | `register.tsx` `chart` | `ChartView.swift` | `the header shows the load, its verdict, the slowdown and the 5 and 15 minute averages`, `the chart waits for a second point of history` | `testHeaderShowsLoadVerdictSlowdownAndAverages` | done |
| Small chart beside the ponytail band | `register.tsx` | — | `the plot shows only while ponytail is expanded` | — | n/a |
| Widget placement (number + word only) | `register.tsx` | — | `the widget shows only the number and the word` | — | n/a |
| "What is using it?" / "Hide details" toggle | `register.tsx` | `PanelView.swift` | `the details button opens and hides the table and its footer note` | `openingDetailsResetsSortAndSearch`, `testDetailsToggleOpensAndHidesTableAndFooter` | done |
| Opening resets sort to CPU ↓, clears search (`openSorted`) | `hooks/state.ts` | `Store.swift` | `/load opens the pane with the table showing, sorted by CPU` | `openingDetailsResetsSortAndSearch`, `testDetailsStartSortedByCpuWithSystemCollapsed` | done |
| "Measuring per-program use" when `cpuPct` null | `register.tsx` | `PanelView.swift` | `before the first per-program sample the details say they are measuring` | `testDetailsSayMeasuringBeforeTheFirstPerProgramSample` | done |
| Sortable columns Name / Running / CPU / Memory | `hooks/details.tsx` | `TableView.swift` | `each column header sorts by it, and a second press reverses it`, `the table sorts by CPU, collapses sections and finds work by search` | `headerPressDirections`, `testEachColumnHeaderSortsAndASecondPressReverses` | done |
| Stable row order (`arrange()`) | `sample.ts`, `details.tsx` | `Logic.swift`, `Lines.swift` | `rows hold their place between samples until a resort` | `arrangeKeepsPlace`, `rowsHoldStillUntilAHeaderPress`, `testEachColumnHeaderSortsAndASecondPressReverses` | done |
| Sections, "Jobs in …", system collapsed by default | `details.tsx`, `state.ts` | `Lines.swift` | `the table sorts by CPU, collapses sections and finds work by search` | `defaultViewSortsByCpuWithSystemCollapsed`, `collapsingAndSearching`, `testSectionCollapsesAndExpandAllOpensDocker` | done |
| Expand all / Collapse all | `details.tsx` | `TableView.swift` | `expand all opens every section and Docker; collapse all closes them` | `expandAllThenCollapseAll`, `testSectionCollapsesAndExpandAllOpensDocker` | done |
| Search folding case/spaces/dashes (`matches()`) | `sample.ts` | `Logic.swift` | `search ignores case, spaces and dashes`, `typing in search is never overwritten by a redraw` | `searchFolding`, `collapsingAndSearching`, `testSearchFiltersAndSaysWhenNothingMatches` | done |
| "Nothing running matches …" | `details.tsx` | `TableView.swift` | `a search with no hits says so` | `testSearchFiltersAndSaysWhenNothingMatches` | done |
| Docker drill-down (branch · step · owner, age, CPU, memory) | `details.tsx` | `Lines.swift` | `a Docker gate is credited to the session that ran it`, `without CI_SHA a container links to the one docker run using its image` | `defaultViewSortsByCpuWithSystemCollapsed`, `collapsingAndSearching`, `testDockerDrillDownCreditsContainersToSessions` | done |
| `formatAge`, `formatMem` | `sample.ts`, `details.tsx` | `Logic.swift` | `running time reads in seconds, minutes, hours and days`, `a search with no hits says so` | `ages`, `roundingMatchesJavaScript`, `testOldSharedFileShowsHowStaleTheTableIs` | done |
| Footer note (CPU %, Docker, fan speed) | `register.tsx` | `PanelView.swift` | `the details button opens and hides the table and its footer note` | `testDetailsToggleOpensAndHidesTableAndFooter` | done |
| Demo data (`/load demo`) | `hooks/demo.ts` | `demo.json` (generated from demo.ts) | `/load demo shows only made-up sessions and toggles back` | `decodesDemoAndRejectsOldShape`, `testDemoToggleSwitchesBetweenDemoAndSharedFile` | done |
| Sampling (`sample.ts`, `tick`) | `sample.ts`, `register.tsx` | — (v2 decision) | `a job let go of by its shell is still credited through CLAUDE_PID`, `a session is only trusted when its process start time matches`, `labels never repeat raw arguments` | — | n/a |
| Pop out window | — | `MachineLoadApp.swift` | — | `testMenuBarItemOpensThePanelAndPopOutOpensAWindow` | done (Swift only) |
| Stale-table state ("last measured N s ago", > 30 s) | — | `Store.swift` | — | `refreshSetting`, `testOldSharedFileShowsHowStaleTheTableIs` | done (Swift only) |
| Live headline load from `getloadavg()` | — | `Store.swift` | — | `testDemoToggleSwitchesBetweenDemoAndSharedFile`, `testDetailsSayMeasuringBeforeTheFirstPerProgramSample` | done (Swift only) |
| Unique row IDs (container appears twice at the same depth) | `details.tsx` `${parent}/${c.key}` (b331931) | parent-path IDs | `a container listed under its session and under Docker gets two distinct rows` | `rowIdsAreUniqueWhenAContainerShowsTwice` | done |
| Quit button, no Dock icon | — | `MachineLoadApp.swift` | — | `testQuitEndsTheApp` | done (Swift only) |
| Refresh interval setting: "Refresh every" picker (5/10/30/60 s, default 10), labelled "Refresh" (v0.1.10, 02b92be), right-aligned in the header row; when "% slower" would meet it, "% slower" moves under the number (mod v0.1.14 9d2fab2) and the app also hides the "Refresh" label (ViewThatFits; the mod cannot, panes are not told their width; window minimum 370 pt, set by the 340 pt chart); `~/.claude/state/machine-load-settings.json` `{"refreshSeconds": N}`, anything else means 10 | `parseRefreshSeconds`, `saveRefreshSeconds` (hooks/sample.ts, register.tsx), v0.1.6 | `Settings` (Model.swift), `Store.refreshSeconds`, picker in PanelView; app-only stale rule max(30 s, 3 × interval) | `the shared refresh setting accepts only 5, 10, 30 or 60 seconds`, `picking a refresh interval saves it to the file the Mac app reads` | `refreshSetting`, `testRefreshPickerWritesTheSharedSettingsFile` | done |
| Details hint "ready after the next sample" | register.tsx, v0.1.6 | PanelView | `before the first per-program sample the details say they are measuring` | `testDetailsSayMeasuringBeforeTheFirstPerProgramSample` | done |
