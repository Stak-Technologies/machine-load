import Foundation

/// Reads the Claude session registry for snapshots written before mod 0.1.28, which carry no `idleSessions`.
enum Registry {
    static let directory = Store.testDir?.appending(path: "sessions")
        ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/sessions")

    static func read(_ directory: URL = Registry.directory) -> [RegisteredSession] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { name in
            guard let data = try? Data(contentsOf: directory.appending(path: name)),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = (json["pid"] as? NSNumber)?.intValue else { return nil }
            return RegisteredSession(pid: pid, name: json["name"] as? String ?? "", cwd: json["cwd"] as? String ?? "",
                                     status: json["status"] as? String, statusAtMs: (json["statusUpdatedAt"] as? NSNumber)?.doubleValue)
        }
    }

    /// Resident memory in KB for the pids that are still running; a pid that has ended is simply absent. It lists every
    /// process because `ps -p` prints nothing at all when any one pid is invalid.
    static func rssKb(of pids: [Int]) -> [Int: Int] {
        guard !pids.isEmpty else { return [:] }
        let wanted = Set(pids)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-ax", "-o", "pid=,rss="]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        var result: [Int: Int] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: " ").compactMap { Int($0) }
            if parts.count == 2, wanted.contains(parts[0]) { result[parts[0]] = parts[1] }
        }
        return result
    }

    /// Only sessions idle long enough are looked up in `ps`, and only those still running are listed.
    static func idle(nowMs: Double, directory: URL = Registry.directory) -> [IdleSession] {
        let candidates = idleSessions(read(directory), rssKbByPid: [:], nowMs: nowMs)
        let rss = rssKb(of: candidates.map(\.pid))
        let running = read(directory).filter { rss[$0.pid] != nil }
        return idleSessions(running, rssKbByPid: rss, nowMs: nowMs)
    }
}
