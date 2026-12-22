import Foundation

// Mirrors types/index.d.ts. Numbers are Double because the mod writes plain JSON numbers.
// Group and Section are called LoadGroup and LoadSection because SwiftUI already uses those names.
struct ContainerRow: Codable, Hashable {
    let key: String
    let label: String
    let branch: String?
    let step: String?
    let cpu: Double
    let memMb: Double
    let ageSec: Double?
    let owner: String?
    let folder: String?
}

struct ProcRow: Codable, Hashable {
    let key: String
    let pid: Int
    let label: String
    let folder: String?
    let cpu: Double
    let memMb: Double
    let ageSec: Double?
    let containers: [ContainerRow]
}

struct LoadGroup: Codable, Hashable {
    let key: String
    let title: String
    let cpu: Double
    let procs: [ProcRow]
    let containers: [ContainerRow]
}

struct LoadSection: Codable, Hashable {
    let key: String
    let title: String
    let cpu: Double
    let groups: [LoadGroup]
}

struct HistoryPoint: Codable, Hashable {
    let at: Double
    let load: Double
}

/// A Claude session that has sat idle for a while (`IdleSession` in types/index.d.ts).
struct IdleSession: Codable, Hashable {
    let pid: Int
    let name: String
    let folder: String
    let idleSec: Double
    let memMb: Double
}

/// A recently used Codex chat; it has no program of its own (`CodexChat` in types/index.d.ts).
struct CodexChat: Codable, Hashable {
    let id: String
    let name: String
    let idleSec: Double
}

struct Snapshot: Codable, Hashable {
    let at: Double
    let load1: Double
    let load5: Double
    let load15: Double
    let cores: Int
    let cpuPct: Double?
    /// Share of the whole Mac spent in macOS itself; absent in snapshots written before mod 0.1.16.
    let cpuSystemPct: Double?
    let gpuPct: Double?
    let memFreePct: Double?
    /// What the memory compressor occupies and the Mac's total; absent in snapshots written before mod 0.1.21.
    let compressedGb: Double?
    let memTotalGb: Double?
    let runnable: Int
    let sections: [LoadSection]
    let history: [HistoryPoint]
    /// Absent in snapshots written before mod 0.1.28; the app then reads the session registry itself.
    var idleSessions: [IdleSession]? = nil
    /// Newest first; absent in snapshots written before mod 0.1.31.
    var codexChats: [CodexChat]? = nil
}

/// The mod's shared file is `{ snapshot, cpuSec }`; `cpuSec` is only for the sampler, so it is not decoded.
struct SharedFile: Codable {
    let snapshot: Snapshot

    /// nil for anything that is not the current shape, like the mod's `Array.isArray(sections)` check.
    static func decode(_ data: Data) -> Snapshot? {
        try? JSONDecoder().decode(SharedFile.self, from: data).snapshot
    }
}

enum Demo {
    static let snapshot: Snapshot = {
        guard let url = Bundle.main.url(forResource: "demo", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let snap = SharedFile.decode(data)
        else { fatalError("demo.json is missing from the app bundle; run macos/scripts/make-demo-json.sh") }
        return snap
    }()
}

/// `~/.claude/state/machine-load-settings.json`, shared with the mod so every session refreshes at the same pace.
enum Settings {
    static let refreshChoices = [5, 10, 30, 60]
    static let defaultRefresh = 10

    static func refreshSeconds(_ data: Data?) -> Int {
        guard let data, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let seconds = object["refreshSeconds"] as? Int, refreshChoices.contains(seconds)
        else { return defaultRefresh }
        return seconds
    }

    static func encode(refreshSeconds: Int) -> Data {
        Data(#"{"refreshSeconds":\#(refreshSeconds)}"#.utf8)
    }

    /// Three missed writes, but never under 30 s, so slow refreshes don't read as stale.
    static func staleAfterMs(_ refreshSeconds: Int) -> Double {
        Double(max(30, 3 * refreshSeconds)) * 1000
    }
}
