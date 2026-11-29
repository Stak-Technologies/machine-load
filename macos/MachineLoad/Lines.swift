import Foundation

// Port of hooks/details.tsx: the snapshot's sections become one flat list of indented rows, and the table only draws them.

enum SortColumn: String { case name, age, cpu, mem }

/// Mirrors `View` in types/index.d.ts and `DEFAULT_VIEW` in hooks/state.ts.
struct ViewState: Equatable {
    var column: SortColumn = .cpu
    var isDescending = true
    var collapsed: [String] = ["system"]
    var expanded: [String] = []
    var query = ""
    var resorts = 0

    /// `openSorted` in hooks/state.ts.
    mutating func openSorted() {
        query = ""
        column = .cpu
        isDescending = true
        resorts += 1
    }

    mutating func pressHeader(_ pressed: SortColumn) {
        isDescending = column == pressed ? !isDescending : pressed != .name
        column = pressed
        resorts += 1
    }

    enum ToggleList { case collapsed, expanded }

    mutating func toggle(_ list: ToggleList, _ key: String) {
        switch list {
        case .collapsed: collapsed = collapsed.contains(key) ? collapsed.filter { $0 != key } : collapsed + [key]
        case .expanded: expanded = expanded.contains(key) ? expanded.filter { $0 != key } : expanded + [key]
        }
    }

    func isAllOpen(_ snap: Snapshot) -> Bool {
        collapsed.isEmpty && Self.expandable(snap).allSatisfy(expanded.contains)
    }

    mutating func toggleAll(_ snap: Snapshot) {
        if isAllOpen(snap) {
            collapsed = snap.sections.flatMap { [$0.key] + $0.groups.map(\.key) }
            expanded = []
        } else {
            collapsed = []
            expanded = Self.expandable(snap)
        }
    }

    private static func expandable(_ snap: Snapshot) -> [String] {
        snap.sections.flatMap { $0.groups.flatMap { $0.procs.filter { !$0.containers.isEmpty }.map(\.key) } }
    }
}

struct Line: Identifiable, Equatable {
    struct Toggle: Equatable {
        let list: ViewState.ToggleList
        let key: String
        let isOpen: Bool
    }

    let id: String
    let depth: Int
    let name: String
    var sub: String? = nil
    let age: Double?
    let cpu: Double
    let mem: Double
    var isBold = false
    var toggle: Toggle? = nil

    var ageSort: Double { age ?? -1 }
}

private struct Metric {
    let name: String
    let age: Double
    let cpu: Double
    let mem: Double
}

private func procMetric(_ p: ProcRow) -> Metric { Metric(name: p.label, age: p.ageSec ?? -1, cpu: p.cpu, mem: p.memMb) }
private func containerMetric(_ c: ContainerRow) -> Metric {
    Metric(name: "\(c.label) \(c.branch ?? "")", age: c.ageSec ?? -1, cpu: c.cpu, mem: c.memMb)
}
private func groupMetric(_ g: LoadGroup) -> Metric {
    Metric(
        name: g.title,
        age: ([-1] + g.procs.map { $0.ageSec ?? -1 } + g.containers.map { $0.ageSec ?? -1 }).max()!,
        cpu: g.cpu,
        mem: g.procs.reduce(0) { $0 + $1.memMb } + g.containers.reduce(0) { $0 + $1.memMb }
    )
}

/// Keeps each list's row order between samples, like the module-level `orders` map in details.tsx.
final class LineBuilder {
    private var orders: [String: [String]] = [:]
    private var seenResorts = -1

    func build(_ snap: Snapshot, _ view: ViewState) -> [Line] {
        let isResort = view.resorts != seenResorts
        seenResorts = view.resorts
        let query = view.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isSearching = !query.isEmpty
        let sign: Double = view.isDescending ? -1 : 1

        func compare(_ x: Metric, _ y: Metric) -> Double {
            switch view.column {
            case .name: return sign * Double(x.name.localizedCompare(y.name).rawValue)
            case .age: return sign * (x.age - y.age)
            case .cpu: return sign * (x.cpu - y.cpu)
            case .mem: return sign * (x.mem - y.mem)
            }
        }
        func ordered<T>(_ parent: String, _ items: [T], _ keyOf: (T) -> String, _ metric: (T) -> Metric) -> [T] {
            let result = arrange(orders[parent], items, keyOf: keyOf, compare: { compare(metric($0), metric($1)) }, isResort: isResort)
            orders[parent] = result.map(keyOf)
            return result
        }
        func isOpen(_ key: String) -> Bool { isSearching || !view.collapsed.contains(key) }
        func isExpanded(_ key: String) -> Bool { isSearching || view.expanded.contains(key) }
        func containerHit(_ c: ContainerRow) -> Bool { matches(query, c.label, c.branch, c.step, c.owner, c.folder) }

        var lines: [Line] = []
        func containerLine(_ c: ContainerRow, parent: String, depth: Int, showOwner: Bool) -> Line {
            let parts = [c.branch, c.step, showOwner ? "from \(c.owner ?? "no session found")" : "in Docker"]
            return Line(
                id: "\(parent)/\(c.key)", depth: depth, name: c.label,
                sub: parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                age: c.ageSec, cpu: c.cpu, mem: c.memMb
            )
        }

        func addGroup(_ group: LoadGroup, depth: Int) {
            let groupHit = matches(query, group.title)
            let procs = group.procs.filter {
                !isSearching || groupHit || matches(query, $0.label, $0.folder) || $0.containers.contains(where: containerHit)
            }
            let containers = group.containers.filter { !isSearching || groupHit || containerHit($0) }
            for proc in ordered("\(group.key)/p", procs, \.key, procMetric) {
                let hasContainers = !proc.containers.isEmpty
                lines.append(Line(
                    id: proc.key, depth: depth, name: proc.label, sub: proc.folder,
                    age: proc.ageSec, cpu: proc.cpu, mem: proc.memMb,
                    toggle: hasContainers ? Line.Toggle(list: .expanded, key: proc.key, isOpen: isExpanded(proc.key)) : nil
                ))
                if hasContainers && isExpanded(proc.key) {
                    let shown = proc.containers.filter { !isSearching || matches(query, proc.label) || containerHit($0) }
                    for c in ordered("\(proc.key)/c", shown, \.key, containerMetric) {
                        lines.append(containerLine(c, parent: proc.key, depth: depth + 1, showOwner: true))
                    }
                }
            }
            for c in ordered("\(group.key)/c", containers, \.key, containerMetric) {
                lines.append(containerLine(c, parent: group.key, depth: depth, showOwner: false))
            }
        }

        for section in snap.sections {
            let groups = section.groups.filter { g in
                !isSearching
                    || matches(query, g.title)
                    || g.procs.contains { p in matches(query, p.label, p.folder) || p.containers.contains(where: containerHit) }
                    || g.containers.contains(where: containerHit)
            }
            if groups.isEmpty { continue }
            let sectionOpen = isOpen(section.key)
            lines.append(Line(
                id: section.key, depth: 0, name: "\(section.title) (\(groups.count))",
                age: nil, cpu: groups.reduce(0) { $0 + $1.cpu }, mem: groups.reduce(0) { $0 + groupMetric($1).mem },
                isBold: true, toggle: Line.Toggle(list: .collapsed, key: section.key, isOpen: sectionOpen)
            ))
            if !sectionOpen { continue }
            let isFlat = section.key == "system"
            for group in ordered(section.key, groups, \.key, groupMetric) {
                if isFlat {
                    addGroup(group, depth: 1)
                    continue
                }
                let metric = groupMetric(group)
                lines.append(Line(
                    id: group.key, depth: 1, name: section.key == "detached" ? "Jobs in \(group.title)" : group.title,
                    age: metric.age < 0 ? nil : metric.age, cpu: group.cpu, mem: metric.mem,
                    toggle: Line.Toggle(list: .collapsed, key: group.key, isOpen: isOpen(group.key))
                ))
                if isOpen(group.key) { addGroup(group, depth: 2) }
            }
        }
        return lines
    }
}
