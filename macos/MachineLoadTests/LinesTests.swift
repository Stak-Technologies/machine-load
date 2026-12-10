import Foundation
import Testing
@testable import MachineLoad

// Same snapshot as tests/details.test.tsx in the mod, so both sides are checked against the same inputs.
private func row(_ key: String, _ label: String, _ cpu: Double, containers: [ContainerRow] = []) -> ProcRow {
    ProcRow(key: key, pid: 1, label: label, folder: nil, cpu: cpu, memMb: 10, ageSec: 60, containers: containers)
}

private let gate = ContainerRow(key: "c1", label: "CI gate (acme-backend)", branch: "feature/billing", step: "jobs: unit",
                                cpu: 150, memMb: 2048, ageSec: 3600, owner: "Billing API", folder: "acme-backend-billing")

private let snap = Snapshot(
    at: 1, load1: 18.4, load5: 10, load15: 8, cores: 10, cpuPct: 50, cpuSystemPct: nil, gpuPct: 10, memFreePct: 60, compressedGb: nil, memTotalGb: nil, runnable: 20,
    sections: [
        LoadSection(key: "sessions", title: "Claude sessions", cpu: 90, groups: [
            LoadGroup(key: "s1", title: "Billing API", cpu: 60, procs: [row("p1", "Jest test worker", 60)], containers: [gate]),
            LoadGroup(key: "s2", title: "Mobile release", cpu: 30, procs: [row("p2", "Next.js dev server", 30)], containers: []),
        ]),
        LoadSection(key: "system", title: "Mac apps and system", cpu: 300, groups: [
            LoadGroup(key: "system", title: "Mac apps and system", cpu: 300,
                      procs: [row("p3", "Docker Linux VM (all containers)", 300, containers: [gate])], containers: []),
        ]),
    ],
    history: []
)

private func names(_ lines: [Line]) -> [String] { lines.map(\.name) }

@Test func defaultViewSortsByCpuAndStartsExpanded() {
    var view = ViewState()
    view.openSorted()
    let lines = LineBuilder().build(snap, view)
    let n = names(lines)
    #expect(n.firstIndex(of: "Billing API")! < n.firstIndex(of: "Mobile release")!)
    #expect(n.contains("Mac apps and system (1)"))
    #expect(n.contains("Docker Linux VM (all containers)"))
    #expect(lines.first { $0.id == "s1/c1" }?.sub == "feature/billing · jobs: unit · in Docker")
}

@Test func collapsingAndSearching() {
    var view = ViewState()
    let builder = LineBuilder()
    view.toggle("s1")
    #expect(!names(builder.build(snap, view)).contains("Jest test worker"))

    view.query = "mobile release"
    let found = names(builder.build(snap, view))
    #expect(found.contains("Mobile release"))
    #expect(!found.contains { $0.contains("Billing API") })

    view.query = "feature/billing"
    let gateLines = builder.build(snap, view).filter { $0.name == "CI gate (acme-backend)" }
    #expect(gateLines.contains { $0.sub?.contains("from Billing API") == true })
}

@Test func startsFullyOpenSoOnePressCollapsesAllAndAnotherExpandsAll() {
    var view = ViewState()
    #expect(view.isAllOpen(snap))
    #expect(LineBuilder().build(snap, view).contains { $0.id == "p3/c1" })
    view.toggleAll(snap)
    #expect(!view.isAllOpen(snap))
    #expect(names(LineBuilder().build(snap, view)) == ["Claude sessions (2)", "Mac apps and system (1)"])
    view.toggleAll(snap)
    #expect(view.isAllOpen(snap))
}

@Test func rowIdsAreUniqueWhenAContainerShowsTwice() {
    let view = ViewState()
    let ids = LineBuilder().build(snap, view).map(\.id)
    #expect(Set(ids).count == ids.count)
}

@Test func rowsStayCpuSortedWhenValuesChangeAndRowsAreNew() {
    let builder = LineBuilder()
    let view = ViewState()
    func sessions(_ a: Double, _ b: Double, _ extra: [LoadGroup] = []) -> Snapshot {
        Snapshot(at: 2, load1: 1, load5: 1, load15: 1, cores: 10, cpuPct: 1, cpuSystemPct: nil, gpuPct: nil, memFreePct: nil, compressedGb: nil, memTotalGb: nil, runnable: 1,
                 sections: [LoadSection(key: "sessions", title: "Claude sessions", cpu: 90, groups: [
                     LoadGroup(key: "s1", title: "Billing API", cpu: a, procs: [], containers: []),
                     LoadGroup(key: "s2", title: "Mobile release", cpu: b, procs: [], containers: []),
                 ] + extra)], history: [])
    }
    #expect(names(builder.build(sessions(5, 80), view)).prefix(3) == ["Claude sessions (2)", "Mobile release", "Billing API"])
    #expect(names(builder.build(sessions(90, 80), view)).prefix(3) == ["Claude sessions (2)", "Billing API", "Mobile release"])
    let added = LoadGroup(key: "s3", title: "New one", cpu: 95, procs: [], containers: [])
    #expect(names(builder.build(sessions(90, 80, [added]), view)).prefix(4) == ["Claude sessions (3)", "New one", "Billing API", "Mobile release"])
}

@Test func headerPressDirections() {
    var view = ViewState()
    view.pressHeader(.name)
    #expect(view.column == .name && !view.isDescending)
    view.pressHeader(.name)
    #expect(view.isDescending)
    view.pressHeader(.mem)
    #expect(view.column == .mem && view.isDescending)
}

@MainActor @Test func openingDetailsResetsSortAndSearch() {
    let store = Store()
    store.view.query = "billing"
    store.view.pressHeader(.name)
    store.openDetails()
    #expect(store.isDetailsOpen)
    #expect(store.view.query == "" && store.view.column == .cpu && store.view.isDescending)
}

@MainActor @Test func metersCollapsedIsRememberedAcrossLaunches() throws {
    let name = "machine-load-unit-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(!Store(defaults: defaults).isMetersCollapsed)
    Store(defaults: defaults).isMetersCollapsed = true
    #expect(Store(defaults: defaults).isMetersCollapsed)
    Store(defaults: defaults).isMetersCollapsed = false
    #expect(!Store(defaults: defaults).isMetersCollapsed)
}

@MainActor @Test func diagnosisCollapsedIsRememberedAcrossLaunches() throws {
    let name = "machine-load-unit-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(!Store(defaults: defaults).isDiagnosisCollapsed)
    Store(defaults: defaults).isDiagnosisCollapsed = true
    #expect(Store(defaults: defaults).isDiagnosisCollapsed)
    #expect(!Store(defaults: defaults).isMetersCollapsed)
}
