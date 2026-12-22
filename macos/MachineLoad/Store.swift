import Foundation
import Observation

@MainActor
@Observable
final class Store {
    /// UI tests set this to a temp folder: they feed their own snapshot and never change Michael's real refresh setting or
    /// demo choice.
    nonisolated static let testDir = ProcessInfo.processInfo.environment["MACHINE_LOAD_TEST_DIR"].map { URL(fileURLWithPath: $0) }
    static let fileURL = testDir?.appending(path: "machine-load-v2.json")
        ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/state/machine-load-v2.json")
    static let settingsURL = testDir?.appending(path: "machine-load-settings.json")
        ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/state/machine-load-settings.json")

    /// The last snapshot the mod wrote, however old.
    private(set) var file: Snapshot?
    private(set) var live: (load1: Double, load5: Double, load15: Double)?
    private(set) var now = Date()
    var isDemo = UserDefaults.standard.bool(forKey: "isDemo") {
        didSet { if Self.testDir == nil { UserDefaults.standard.set(isDemo, forKey: "isDemo") } }
    }
    /// Shared with the mod and other sessions; changing it here writes the shared file.
    var refreshSeconds = Settings.refreshSeconds(try? Data(contentsOf: Store.settingsURL)) {
        didSet {
            guard refreshSeconds != oldValue else { return }
            try? FileManager.default.createDirectory(at: Self.settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Settings.encode(refreshSeconds: refreshSeconds).write(to: Self.settingsURL, options: .atomic)
            schedule()
        }
    }
    /// The app's own choice, not shared with the mod (it keeps its own in `$.store`).
    var isMetersCollapsed: Bool {
        didSet { defaults?.set(isMetersCollapsed, forKey: "isMetersCollapsed") }
    }
    var isDiagnosisCollapsed: Bool {
        didSet { defaults?.set(isDiagnosisCollapsed, forKey: "isDiagnosisCollapsed") }
    }
    var isIdleCollapsed: Bool {
        didSet { defaults?.set(isIdleCollapsed, forKey: "isIdleCollapsed") }
    }
    /// From the session registry, used only when the shared snapshot has no `idleSessions` of its own.
    private(set) var registryIdle: [IdleSession] = []
    var idleNotice: String?
    /// The program whose Stop button was pressed once; a second press on the same one ends it.
    var pendingStop: Int?
    var stopNotice: String?
    var isDetailsOpen = false
    var view = ViewState()

    @ObservationIgnored let builder = LineBuilder()
    @ObservationIgnored private var timer: Timer?
    /// nil in UI tests, so they never change Michael's real choice; they set the starting value with a launch argument.
    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults? = Store.testDir == nil ? .standard : nil) {
        self.defaults = defaults
        isMetersCollapsed = (defaults ?? .standard).bool(forKey: "isMetersCollapsed")
        isDiagnosisCollapsed = (defaults ?? .standard).bool(forKey: "isDiagnosisCollapsed")
        isIdleCollapsed = (defaults ?? .standard).bool(forKey: "isIdleCollapsed")
        refresh()
        schedule()
    }

    /// The mod writes by write-then-rename, which a file watcher would lose track of, so this polls.
    private func schedule() {
        timer?.invalidate()
        let timer = Timer(timeInterval: TimeInterval(refreshSeconds), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        now = Date()
        let shared = Settings.refreshSeconds(try? Data(contentsOf: Self.settingsURL))
        if shared != refreshSeconds { refreshSeconds = shared }
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { live = (loads[0], loads[1], loads[2]) }
        if let data = try? Data(contentsOf: Self.fileURL), let snap = SharedFile.decode(data) { file = snap }
        registryIdle = !isDemo && file?.idleSessions == nil ? Registry.idle(nowMs: now.timeIntervalSince1970 * 1000) : []
    }

    /// First press arms the button, a second press on the same program sends it SIGTERM (never SIGKILL), and only while it is
    /// still listed outside the system section. Demo programs are made up, so their pids are never signalled.
    func pressStop(pid: Int, label: String) {
        guard pendingStop == pid else { pendingStop = pid; return }
        pendingStop = nil
        guard !isDemo, pid > 1, let snap = snapshot, isStillStoppable(snap, pid: pid, label: label) else { return }
        stopNotice = kill(pid_t(pid), SIGTERM) == 0
            ? "Asked \(label) to stop. The load meter updates on the next sample."
            : "Could not stop \(label)."
    }

    /// The snapshot's own list when the mod wrote one, else what the session registry says. Demo mode lists none.
    var idleSessions: [IdleSession] { isDemo ? (Demo.snapshot.idleSessions ?? []) : (file?.idleSessions ?? registryIdle) }

    var codexChats: [CodexChat] { snapshot?.codexChats ?? [] }

    /// Same two-press rule as `pressStop`, for an idle session; ends only the program, so its history is kept.
    func pressStopIdle(pid: Int, name: String) {
        guard pendingStop == pid else { pendingStop = pid; return }
        pendingStop = nil
        guard !isDemo, pid > 1, isStillIdle(idleSessions, pid: pid, name: name) else { return }
        idleNotice = kill(pid_t(pid), SIGTERM) == 0
            ? "Asked \"\(name)\" to stop. Its history is kept; send it a message to pick it up again."
            : "Could not stop \"\(name)\"."
    }

    /// What the table, chart and detail line show.
    var snapshot: Snapshot? { isDemo ? Demo.snapshot : file }

    /// The headline numbers come straight from the Mac, so they stay live with Claude closed.
    var headline: (load1: Double, load5: Double, load15: Double, cores: Int)? {
        if isDemo { return (Demo.snapshot.load1, Demo.snapshot.load5, Demo.snapshot.load15, Demo.snapshot.cores) }
        guard let live else { return nil }
        return (live.load1, live.load5, live.load15, ProcessInfo.processInfo.processorCount)
    }

    /// Seconds since the mod last wrote, when that is long enough to say so.
    var staleSeconds: Double? {
        guard !isDemo, let file else { return nil }
        let ageMs = now.timeIntervalSince1970 * 1000 - file.at
        return ageMs > Settings.staleAfterMs(refreshSeconds) ? ageMs / 1000 : nil
    }

    func openDetails() {
        isDetailsOpen = true
        view.openSorted()
    }
}
