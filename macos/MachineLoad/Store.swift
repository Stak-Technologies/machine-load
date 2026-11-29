import Foundation
import Observation

@MainActor
@Observable
final class Store {
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/state/machine-load-v2.json")
    static let staleAfterMs: Double = 30_000

    /// The last snapshot the mod wrote, however old.
    private(set) var file: Snapshot?
    private(set) var live: (load1: Double, load5: Double, load15: Double)?
    private(set) var now = Date()
    var isDemo = UserDefaults.standard.bool(forKey: "isDemo") {
        didSet { UserDefaults.standard.set(isDemo, forKey: "isDemo") }
    }
    var isDetailsOpen = false
    var view = ViewState()

    @ObservationIgnored let builder = LineBuilder()
    @ObservationIgnored private var timer: Timer?

    init() {
        refresh()
        // The mod writes every 10 s by write-then-rename, which a file watcher would lose track of, so this polls.
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh() {
        now = Date()
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 { live = (loads[0], loads[1], loads[2]) }
        if let data = try? Data(contentsOf: Self.fileURL), let snap = SharedFile.decode(data) { file = snap }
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
        return ageMs > Self.staleAfterMs ? ageMs / 1000 : nil
    }

    func openDetails() {
        isDetailsOpen = true
        view.openSorted()
    }
}
