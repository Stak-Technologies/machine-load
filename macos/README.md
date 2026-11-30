# Machine Load for the menu bar

A native macOS menu bar version of the machine-load Claude Code mod: the load number with a coloured dot in the menu
bar, and on click the same panel as the mod, with the sortable, searchable "What is using it?" table.

![The menu bar panel showing demo data](screenshot-demo.png)

The load number comes straight from the Mac. The chart and table come from `~/.claude/state/machine-load-v2.json`,
which the mod writes at the chosen refresh rate (5, 10, 30 or 60 seconds; default 10, shared with the mod), so they need
at least one Claude Code session with the mod open. When that file misses three writes (never under 30 seconds), the
panel says how old it is.

## Build and run

Needs macOS 14 or newer and Xcode.

```
cd macos
xcodebuild -project MachineLoad.xcodeproj -scheme MachineLoad -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/MachineLoad.app /Applications/
open /Applications/MachineLoad.app
```

The app has no Dock icon; it lives in the menu bar. To start it at login, add it under System Settings > General > Login
Items. A build made on your own Mac runs there without a developer signature; to hand the app to someone else, it has to
be signed and notarized first.

Or open `MachineLoad.xcodeproj` in Xcode and press Run.

## Tests

Unit tests (pure logic, no permissions needed):

```
xcodebuild -project MachineLoad.xcodeproj -scheme MachineLoad test
```

UI tests drive the real app: they open the panel as a window, click every control and check what it shows. They run
against demo data and a temporary folder, so they never change your refresh setting, your demo choice or anything in
`~/.claude/state`. While they run they move the mouse, so leave the Mac alone.

```
xcodebuild test -project MachineLoad.xcodeproj -scheme MachineLoadUITests
```

One-time setup: macOS has to allow "automation mode" before any UI test can run. The first run asks for your password;
if no one answers, the run fails with "Timed out while enabling automation mode" and other test runs hang until the
prompt is dismissed. To stop it asking on every run, turn the prompt off once (needs an admin password):

```
automationmodetool enable-automationmode-without-authentication
```

Tests in both targets are listed per feature in `SYNC.md`.

`project.yml` is the source of the Xcode project. After adding or removing files run `xcodegen` here; do not change
project settings in Xcode, or the next `xcodegen` run drops them.

Demo data comes from the mod's `hooks/demo.ts`. After that file changes, run `scripts/make-demo-json.sh`.

## Keeping it in step with the mod

`SYNC.md` lists every mod feature and its Swift counterpart. `PLAN.md` records the design decisions.
