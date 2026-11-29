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

func explain(_ load: Double, _ cores: Int) -> String {
    let rounded = jsRound(load)
    let meaning = "Load is how many tasks want the processor at once, averaged over the last minute."
    if load <= Double(cores) {
        return "\(meaning) \(rounded) wanted it and your Mac has \(cores) cores, so nothing waits: work runs at full speed."
    }
    let slowdown = load / Double(cores)
    let times = toFixed(slowdown, slowdown >= 10 ? 0 : 1)
    let minutes = jsRound(5 * slowdown)
    // shortcut: assumes the work is processor-bound and shares the cores evenly; disk- or network-bound work slows less.
    return "\(meaning) \(rounded) wanted it, but your Mac has \(cores) cores, so work runs about \(times)× slower: a 5-minute job takes about \(minutes) minutes."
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
