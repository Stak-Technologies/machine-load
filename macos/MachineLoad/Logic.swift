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

/// Rows keep the place they had so the list stays still between samples; a resort (header click) re-sorts all.
func arrange<T>(_ previous: [String]?, _ items: [T], keyOf: (T) -> String, compare: (T, T) -> Double, isResort: Bool) -> [T] {
    let sorted = jsSorted(items, compare)
    guard !isResort, let previous else { return sorted }
    var place: [String: Int] = [:]
    for (i, key) in previous.enumerated() { place[key] = i }
    let kept = jsSorted(items.filter { place[keyOf($0)] != nil }) { Double(place[keyOf($0)]! - place[keyOf($1)]!) }
    let added = sorted.filter { place[keyOf($0)] == nil }
    return kept + added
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
