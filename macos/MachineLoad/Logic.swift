import Foundation

// Ports of the pure helpers in hooks/sample.ts, hooks/register.tsx and hooks/details.tsx. Keep wording identical.

enum Tone { case calm, busy, overloaded }

struct Verdict: Equatable {
    let word: String
    let tone: Tone
}

func verdict(_ load: Double, _ cores: Int) -> Verdict {
    let ratio = load / Double(cores)
    if ratio < 0.7 { return Verdict(word: "Calm", tone: .calm) }
    if ratio < 1.5 { return Verdict(word: "Busy", tone: .busy) }
    return Verdict(word: "Overloaded", tone: .overloaded)
}

/// JavaScript's `Math.round`.
func jsRound(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }

/// JavaScript's `toFixed`: an exact tie such as 7.25 rounds up to "7.3", where `%.1f` would give "7.2".
func toFixed(_ x: Double, _ digits: Int) -> String {
    var exact = Decimal(string: String(format: "%.60f", x)) ?? Decimal(x)
    var rounded = Decimal()
    NSDecimalRound(&rounded, &exact, digits, .plain)
    return String(format: "%.\(digits)f", NSDecimalNumber(decimal: rounded).doubleValue)
}

func formatLoad(_ load: Double) -> String { load >= 100 ? toFixed(load, 0) : toFixed(load, 1) }

func pct(_ value: Double?) -> String { value.map { "\(jsRound($0))%" } ?? "…" }

func explain(_ cores: Int) -> String {
    "Load is how many tasks want the processor at once, averaged over the last minute. Your Mac has \(cores) cores: up to \(cores) runs at full speed, and \(cores * 2) means everything takes twice as long."
}

// shortcut: assumes processor-bound work sharing the cores evenly; disk- or network-bound work slows less.
func slowdown(_ load: Double, _ cores: Int) -> (headline: String, example: String?) {
    if load <= Double(cores) { return ("No slowdown", nil) }
    let factor = load / Double(cores)
    let percent = jsRound((factor - 1) * 100).formatted(.number.locale(Locale(identifier: "en_US")))
    return ("\(percent)% slower", "(a 5-min job takes \(jsRound(5 * factor)) min)")
}

func formatAge(_ seconds: Double?) -> String {
    guard let seconds else { return "" }
    let sec = Int(seconds)
    if sec < 60 { return "\(sec)s" }
    let min = sec / 60
    if min < 60 { return "\(min)m" }
    let hours = min / 60
    if hours < 24 { return "\(hours)h \(min % 60)m" }
    return "\(hours / 24)d \(hours % 24)h"
}

func formatMem(_ mb: Double) -> String {
    mb >= 1024 ? "\(toFixed(mb / 1024, 1)) GB" : "\(Int(mb)) MB"
}

private func fold(_ text: String) -> String {
    String(text.lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.map(Character.init))
}

/// "billing api" finds "billing-api-worktree": spaces, dashes and case are ignored.
func matches(_ query: String, _ texts: String?...) -> Bool {
    let words = query.lowercased().split(whereSeparator: \.isWhitespace).map { fold(String($0)) }.filter { !$0.isEmpty }
    let hay = fold(texts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "))
    return words.isEmpty || words.allSatisfy { hay.contains($0) } || hay.contains(words.joined())
}

/// Stable sort with a JavaScript-style comparator (negative means `a` first), like `Array.prototype.sort`.
func jsSorted<T>(_ items: [T], _ compare: (T, T) -> Double) -> [T] {
    items.enumerated().sorted { a, b in
        let order = compare(a.element, b.element)
        return order != 0 ? order < 0 : a.offset < b.offset
    }.map(\.element)
}

/// `severity()` in hooks/sample.ts: no value reads as calm.
func severity(_ value: Double?, warnAt: Double, badAt: Double) -> Tone {
    guard let value else { return .calm }
    return value >= badAt ? .overloaded : value >= warnAt ? .busy : .calm
}

/// One row of the mod's meter box (`meters()` in hooks/register.tsx).
struct Meter: Equatable {
    let label: String
    let value: Double?
    let tone: Tone
    let note: String
    /// The bar's solid share and the lighter macOS share after it, both in percent of the bar.
    let own: Double
    let system: Double
}

func meters(_ snap: Snapshot) -> [Meter] {
    func meter(_ label: String, _ value: Double?, _ warnAt: Double, _ badAt: Double, _ note: String, system: Double = 0) -> Meter {
        let filled = max(0, min(100, value ?? 0))
        return Meter(label: label, value: value, tone: severity(value, warnAt: warnAt, badAt: badAt), note: note,
                     own: max(0, filled - system), system: min(system, filled))
    }
    let used = snap.memFreePct.map { 100 - $0 }
    let cpuNote = if let cpu = snap.cpuPct, let sys = snap.cpuSystemPct {
        "\(jsRound(cpu - sys))% programs, \(jsRound(sys))% macOS itself"
    } else {
        "busy across all cores"
    }
    return [
        meter("Processor", snap.cpuPct, 70, 90, cpuNote, system: snap.cpuSystemPct ?? 0),
        meter("Memory", used, 75, 90, "\(pct(snap.memFreePct)) free"),
        meter("Graphics", snap.gpuPct, 70, 90, "graphics chip busy"),
    ]
}

/// The box border's tone: the worst row, or nil when every row is calm.
func worstTone(_ rows: [Meter]) -> Tone? {
    rows.contains { $0.tone == .overloaded } ? .overloaded : rows.contains { $0.tone == .busy } ? .busy : nil
}

/// One of the biggest memory holders listed under a diagnosis.
struct Holder: Equatable {
    let pid: Int
    let label: String
    let memMb: Double
    let session: String
    let isStoppable: Bool
}

struct Diagnosis: Equatable {
    enum Cause { case memory, other }
    let cause: Cause
    let headline: String
    let detail: String
    let holders: [Holder]
}

/// `diagnoseSystem()` in hooks/sample.ts: shown when macOS itself, not the programs, keeps the CPU busy, or when much of
/// the memory is compressed. The app's own process never gets a Stop button.
func diagnoseSystem(_ snap: Snapshot, ownPid: Int = Int(ProcessInfo.processInfo.processIdentifier)) -> Diagnosis? {
    let isSystemBusy = if let system = snap.cpuSystemPct, let cpu = snap.cpuPct { system >= 35 && system > cpu - system } else { false }
    let squeezed: (compressed: Double, total: Double)? = if let compressed = snap.compressedGb, let total = snap.memTotalGb,
        total != 0, compressed / total >= 0.2 { (compressed, total) } else { nil }
    guard isSystemBusy || squeezed != nil else { return nil }
    let all = snap.sections.flatMap { section in
        section.groups.flatMap { group in
            group.procs.map { Holder(pid: $0.pid, label: $0.label, memMb: $0.memMb, session: group.title,
                                     isStoppable: isStoppableSection(section.key) && $0.pid != ownPid) }
        }
    }
    // Swift's sort is not stable, JavaScript's is; the original position breaks ties the same way.
    let holders = all.enumerated().sorted { ($0.element.memMb, $1.offset) > ($1.element.memMb, $0.offset) }.prefix(3).map(\.element)
    if let (compressed, total) = squeezed {
        return Diagnosis(
            cause: .memory, headline: isSystemBusy ? "macOS is busy squeezing memory" : "Memory is heavily compressed",
            detail: "\(toFixed(compressed, 0)) GB of \(toFixed(total, 0)) GB is compressed. Compressing and swapping count as system CPU. It eases only when the biggest holders below quit.",
            holders: holders)
    }
    return Diagnosis(
        cause: .other, headline: "macOS itself is busy, and memory is not the cause",
        detail: "Likely disk work (Spotlight indexing, backups) or many short programs starting. No single program is charged for it.",
        holders: holders)
}

/// `stopProcess` in hooks/register.tsx: a program can be stopped only while it is still the one listed outside the system section.
func isStillStoppable(_ snap: Snapshot, pid: Int, label: String) -> Bool {
    snap.sections.contains { isStoppableSection($0.key) && $0.groups.contains { $0.procs.contains { $0.pid == pid && $0.label == label } } }
}

// MARK: - Idle sessions (mod 0.1.28)

/// `IDLE_AFTER_SEC` in hooks/sample.ts.
let idleAfterSec: Double = 30 * 60

/// The fields of one `~/.claude/sessions/<pid>.json` that the idle list needs (`SessionInfo` in hooks/sample.ts).
struct RegisteredSession: Equatable {
    let pid: Int
    let name: String
    let cwd: String
    let status: String?
    let statusAtMs: Double?
}

/// `idleSessions()` in hooks/sample.ts: idle for 30 minutes or more, longest first. `rssKbByPid` is each program's memory.
func idleSessions(_ sessions: [RegisteredSession], rssKbByPid: [Int: Int], nowMs: Double) -> [IdleSession] {
    let idle: [IdleSession] = sessions.compactMap { s in
        guard s.status == "idle", let at = s.statusAtMs, at != 0 else { return nil }
        let idleSec = ((nowMs - at) / 1000).rounded(.toNearestOrAwayFromZero)
        guard idleSec >= idleAfterSec else { return nil }
        let folder = (s.cwd as NSString).lastPathComponent
        return IdleSession(pid: s.pid, name: s.name.isEmpty ? folder : s.name, folder: folder, idleSec: idleSec,
                           memMb: (Double(rssKbByPid[s.pid] ?? 0) / 1024).rounded(.toNearestOrAwayFromZero))
    }
    return jsSorted(idle) { $1.idleSec - $0.idleSec }
}

/// `formatIdle` in hooks/register.tsx: minutes under an hour, "h min" under a day, otherwise "d h".
func formatIdle(_ sec: Double) -> String {
    if sec >= 86400 { return "\(Int(sec / 86400)) d \(Int(sec.truncatingRemainder(dividingBy: 86400) / 3600)) h" }
    if sec >= 3600 { return "\(Int(sec / 3600)) h \(Int(sec.truncatingRemainder(dividingBy: 3600) / 60)) min" }
    return "\(Int(sec / 60)) min"
}

/// With no idle Claude session the tile is headed by the Codex chats it lists.
func idleHeadline(_ idle: [IdleSession], chats: Int = 0) -> String {
    idle.isEmpty
        ? "\(chats) recent Codex chats"
        : "\(idle.count) idle Claude sessions hold \(toFixed(idle.reduce(0) { $0 + $1.memMb } / 1024, 1)) GB"
}

/// The second press re-checks that the same session is still on the idle list.
func isStillIdle(_ idle: [IdleSession], pid: Int, name: String) -> Bool {
    idle.contains { $0.pid == pid && $0.name == name }
}

/// Only programs a Claude session started are offered a Stop, never AI apps or the Mac's own.
func isStoppableSection(_ key: String) -> Bool { key == "sessions" || key == "detached" }
