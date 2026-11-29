import SwiftUI

/// The mod's side panel (the `Pane` render in hooks/register.tsx), plus the app's own controls.
struct PanelView: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow
    var isWindow = false

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            if let head = store.headline {
                let mood = verdict(head.load1, head.cores)
                let slow = slowdown(head.load1, head.cores)
                let number = slot(formatLoad(head.load1), widest: "300.0", font: .title.weight(.semibold), color: mood.tone.color)
                let word = slot(mood.word, widest: "Overloaded", font: .body.weight(.medium), color: mood.tone.color)
                let slower = slot(slow.headline, widest: "2,900% slower", font: .body.weight(.medium), color: mood.tone.color)
                let refreshPicker = Picker("Refresh", selection: $store.refreshSeconds) {
                    ForEach(Settings.refreshChoices, id: \.self) { Text(verbatim: "\($0) s").tag($0) }
                }
                .fixedSize()
                .help("How often to measure. Shared with the machine-load mod and every Claude Code session")
                // Narrowing steps: drop the picker first, then move "% slower" under the number. Slots are sized for the widest values, so the steps happen at fixed widths.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .lastTextBaseline, spacing: 8) { number; word; slower; Spacer(minLength: 8); refreshPicker }
                    HStack(alignment: .lastTextBaseline, spacing: 8) { number; word; slower }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .lastTextBaseline, spacing: 8) { number; word }
                        slower
                    }
                }
                if let example = slow.example {
                    Text(verbatim: example).monospacedDigit().foregroundStyle(.secondary)
                }
                Text(verbatim: "5 min \(formatLoad(head.load5)) · 15 min \(formatLoad(head.load15))").monospacedDigit().foregroundStyle(.secondary)
                Text(verbatim: explain(head.cores)).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Measuring this Mac…").foregroundStyle(.secondary)
            }

            if let snap = store.snapshot {
                Group {
                    Text(verbatim: "CPU \(pct(snap.cpuPct)) · GPU \(pct(snap.gpuPct)) · Memory free \(pct(snap.memFreePct)) · \(snap.cores) cores · \(snap.runnable) programs running right now")
                        .monospacedDigit().foregroundStyle(.secondary)
                    if snap.history.count > 1 { ChartView(snap: snap) }
                    if let stale = store.staleSeconds {
                        Text(verbatim: "Table last measured \(formatAge(stale)) ago. It updates while a Claude Code session with the machine-load mod is open.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Button(store.isDetailsOpen ? "Hide details" : "What is using it?") {
                        if store.isDetailsOpen { store.isDetailsOpen = false } else { store.openDetails() }
                    }
                    if store.isDetailsOpen {
                        if snap.cpuPct == nil {
                            Text("Measuring per-program use; ready after the next sample.").foregroundStyle(.secondary)
                        } else {
                            TableView(snap: snap).frame(minHeight: isWindow ? 240 : 380)
                        }
                        Text(verbatim: "CPU % is a share of one core (100% = one core fully busy; \(snap.cores * 100)% = the whole Mac). Docker rows show the CI containers and databases inside Docker's VM, so their CPU is also part of the Docker row. Fan speed needs admin rights on Apple Silicon, so it is not shown.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .opacity(store.staleSeconds == nil ? 1 : 0.6)
            } else {
                Text("The chart and table need a Claude Code session with the machine-load mod open.").font(.caption).foregroundStyle(.secondary)
            }

            Divider()
            HStack {
                Toggle("Demo data", isOn: $store.isDemo).toggleStyle(.checkbox)
                    .help("Made-up sessions, safe for screenshots")
                Spacer()
                if !isWindow {
                    Button("Keep open") {
                        openWindow(id: "panel")
                        NSApp.activate()
                    }
                    .help("Open this panel in a window you can move and resize")
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: isWindow ? nil : 620, alignment: .topLeading)
        .frame(minWidth: isWindow ? 370 : nil, maxWidth: .infinity, maxHeight: isWindow ? .infinity : nil, alignment: .topLeading)
        .onAppear { if store.isDetailsOpen { store.view.openSorted() } }
    }

    /// Reserves the width of `widest` so the header doesn't change layout as the live value changes.
    private func slot(_ text: String, widest: String, font: Font, color: Color) -> some View {
        ZStack(alignment: .leading) {
            Text(verbatim: widest).hidden()
            Text(verbatim: text).foregroundStyle(color)
        }
        .font(font)
        .monospacedDigit()
    }
}
