import SwiftUI

/// The "What is using it?" table from hooks/details.tsx.
struct TableView: View {
    @Environment(Store.self) private var store
    let snap: Snapshot

    var body: some View {
        @Bindable var store = store
        let lines = store.builder.build(snap, store.view)
        let isAllOpen = store.view.isAllOpen(snap)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search", text: $store.view.query,
                          prompt: Text("Search a session, folder, branch or program (e.g. billing api)"))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("search")
                Button(isAllOpen ? "Collapse all" : "Expand all") { store.view.toggleAll(snap) }
                    .accessibilityIdentifier("expandAll")
                    .help(isAllOpen ? "Collapse all sections" : "Expand all sections")
            }
            Table(lines, sortOrder: sortOrder) {
                TableColumn("Name", value: \Line.name) { line in NameCell(store: store, line: line) }
                    .width(min: 200)
                TableColumn("Running", value: \Line.ageSort) { line in
                    Text(verbatim: formatAge(line.age)).monospacedDigit().foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(72)
                TableColumn("CPU", value: \Line.cpu) { line in
                    Text(verbatim: "\(jsRound(line.cpu))%").monospacedDigit().fontWeight(line.isBold ? .semibold : .regular)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(56)
                TableColumn("Memory", value: \Line.mem) { line in
                    Text(verbatim: formatMem(line.mem)).monospacedDigit().foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(76)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds(.enabled)
            .accessibilityIdentifier("table")
            .overlay {
                if lines.isEmpty && !store.view.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(verbatim: "Nothing running matches “\(store.view.query.trimmingCharacters(in: .whitespaces))”.").foregroundStyle(.secondary)
                        .accessibilityIdentifier("noMatches")
                }
            }
        }
    }

    /// The table only reports header clicks; the mod's rules decide the direction and the rows do the sorting.
    private var sortOrder: Binding<[KeyPathComparator<Line>]> {
        Binding(
            get: { [Self.comparator(store.view.column, store.view.isDescending)] },
            set: { newValue in
                guard let first = newValue.first, let column = Self.column(of: first) else { return }
                let current = Self.comparator(store.view.column, store.view.isDescending)
                if column == store.view.column && first.order == current.order { return }
                store.view.pressHeader(column)
            }
        )
    }

    private static func comparator(_ column: SortColumn, _ isDescending: Bool) -> KeyPathComparator<Line> {
        let order: SortOrder = isDescending ? .reverse : .forward
        switch column {
        case .name: return KeyPathComparator(\Line.name, order: order)
        case .age: return KeyPathComparator(\Line.ageSort, order: order)
        case .cpu: return KeyPathComparator(\Line.cpu, order: order)
        case .mem: return KeyPathComparator(\Line.mem, order: order)
        }
    }

    private static func column(of comparator: KeyPathComparator<Line>) -> SortColumn? {
        switch comparator.keyPath {
        case \Line.name: .name
        case \Line.ageSort: .age
        case \Line.cpu: .cpu
        case \Line.mem: .mem
        default: nil
        }
    }
}

/// Gets the store passed in: macOS Table cells can lose environment values while re-sorting, which crashed SwiftUI.
private struct NameCell: View {
    let store: Store
    let line: Line

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let toggle = line.toggle {
                Button {
                    store.view.toggle(toggle.key)
                } label: {
                    Text(verbatim: "\(toggle.isOpen ? "▾" : "▸") \(line.name)").fontWeight(line.isBold ? .semibold : .regular)
                }
                .buttonStyle(.plain)
            } else {
                Text(verbatim: line.name).fontWeight(line.isBold ? .semibold : .regular)
            }
            if let sub = line.sub {
                Text(verbatim: sub).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, CGFloat(line.depth) * 14)
        .lineLimit(1)
        .help(line.sub.map { "\(line.name)\n\($0)" } ?? line.name)
    }
}
