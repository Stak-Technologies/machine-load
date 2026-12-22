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
                let number = Text(verbatim: formatLoad(head.load1)).font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(mood.tone.color).accessibilityIdentifier("load")
                let word = Text(mood.word).fontWeight(.medium).foregroundStyle(mood.tone.color).accessibilityIdentifier("verdict")
                let slower = Text(verbatim: slow.headline).fontWeight(.medium).monospacedDigit().foregroundStyle(mood.tone.color).accessibilityIdentifier("slowdown")
                let refreshPicker = Picker("Refresh", selection: $store.refreshSeconds) {
                    ForEach(Settings.refreshChoices, id: \.self) { Text(verbatim: "\($0) s").tag($0) }
                }
                .fixedSize()
                .accessibilityIdentifier("refreshPicker")
                .help("How often to measure. Shared with the machine-load mod and every Claude Code session")
                // Michael's narrowing rule: when "% slower" would meet the picker, the picker loses its label and "% slower" moves under the number.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .lastTextBaseline, spacing: 8) { number; word; slower; Spacer(minLength: 8); refreshPicker }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .lastTextBaseline, spacing: 8) { number; word; Spacer(minLength: 8); refreshPicker.labelsHidden() }
                        slower
                    }
                }
                if let example = slow.example {
                    Text(verbatim: example).monospacedDigit().foregroundStyle(.secondary).accessibilityIdentifier("slowdownExample")
                }
                Text(verbatim: "5 min \(formatLoad(head.load5)) · 15 min \(formatLoad(head.load15))").monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("loadAverages")
                Text(verbatim: explain(head.cores)).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Measuring this Mac…").foregroundStyle(.secondary)
            }

            if let snap = store.snapshot {
                Group {
                    MeterBox(snap: snap, diagnosis: diagnoseSystem(snap), pendingStop: store.pendingStop, notice: store.stopNotice, isDemo: store.isDemo,
                             isCollapsed: $store.isMetersCollapsed, isDiagnosisCollapsed: $store.isDiagnosisCollapsed) {
                        store.pressStop(pid: $0.pid, label: $0.label)
                    }
                    if !store.idleSessions.isEmpty || !store.codexChats.isEmpty {
                        IdleBox(idle: store.idleSessions, chats: store.codexChats, pendingStop: store.pendingStop, notice: store.idleNotice, isDemo: store.isDemo,
                                isCollapsed: $store.isIdleCollapsed) {
                            store.pressStopIdle(pid: $0.pid, name: $0.name)
                        }
                    }
                    if snap.history.count > 1 { ChartView(snap: snap) }
                    if let stale = store.staleSeconds {
                        Text(verbatim: "Table last measured \(formatAge(stale)) ago. It updates while a Claude Code session with the machine-load mod is open.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Button(store.isDetailsOpen ? "Hide details" : "What is using it?") {
                        if store.isDetailsOpen { store.isDetailsOpen = false } else { store.openDetails() }
                    }
                    .accessibilityIdentifier("detailsToggle")
                    if store.isDetailsOpen {
                        if snap.cpuPct == nil {
                            Text("Measuring per-program use; ready after the next sample.").foregroundStyle(.secondary).accessibilityIdentifier("measuring")
                        } else {
                            TableView(snap: snap).frame(minHeight: isWindow ? 240 : 380)
                        }
                        Text(verbatim: "CPU % is a share of one core (100% = one core fully busy; \(snap.cores * 100)% = the whole Mac). Docker rows show the CI containers and databases inside Docker's VM, so their CPU is also part of the Docker row. Fan speed needs admin rights on Apple Silicon, so it is not shown.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("footerNote")
                    }
                }
                .opacity(store.staleSeconds == nil ? 1 : 0.6)
            } else {
                Text("The chart and table need a Claude Code session with the machine-load mod open.").font(.caption).foregroundStyle(.secondary)
            }

            Divider()
            HStack {
                Toggle("Demo data", isOn: $store.isDemo).toggleStyle(.checkbox).accessibilityIdentifier("demoToggle")
                    .help("Made-up sessions, safe for screenshots")
                Spacer()
                if !isWindow {
                    Button {
                        openWindow(id: "panel")
                        NSApp.activate()
                    } label: {
                        Label("Pop out", systemImage: "arrow.up.forward.square")
                    }
                    .accessibilityIdentifier("popOut")
                    .help("Open this panel in a window you can move and resize")
                }
                Button("Quit") { NSApp.terminate(nil) }.accessibilityIdentifier("quit")
            }
        }
        .padding(14)
        .frame(width: isWindow ? nil : 620, alignment: .topLeading)
        .frame(minWidth: isWindow ? 370 : nil, maxWidth: .infinity, maxHeight: isWindow ? .infinity : nil, alignment: .topLeading)
        .onAppear { if store.isDetailsOpen { store.view.openSorted() } }
    }
}
