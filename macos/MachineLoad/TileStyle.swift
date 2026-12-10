import SwiftUI

/// The mod's tile look (`HOVER_BORDER` in hooks/register.tsx): a rounded border that turns to the accent colour while the
/// pointer is over the tile.
private struct TileStyle: ViewModifier {
    let border: Color?
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isHovering ? Color.accentColor.opacity(0.8) : border ?? Color(nsColor: .separatorColor)))
            .onHover { isHovering = $0 }
    }
}

extension View {
    func tile(border: Color? = nil) -> some View { modifier(TileStyle(border: border)) }
}

/// A tile's full-width header row: pressing anywhere on it opens or closes the tile, so a tall tile never needs scrolling
/// to close it. Shows "▾ title" open and "▸ title" closed unless a custom closed label is given.
struct TileHeader<Closed: View>: View {
    let title: String
    let accessibilityTitle: String
    let hint: String
    let id: String
    @Binding var isCollapsed: Bool
    @ViewBuilder let closedLabel: () -> Closed

    var body: some View {
        Button { isCollapsed.toggle() } label: {
            Group {
                if isCollapsed { closedLabel() } else { Text(verbatim: "▾ \(title)") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(isCollapsed ? "collapsed" : "expanded")
        .accessibilityHint(hint)
        .accessibilityIdentifier(id)
    }
}

extension TileHeader where Closed == Text {
    init(title: String, hint: String, id: String, isCollapsed: Binding<Bool>) {
        self.init(title: title, accessibilityTitle: title, hint: hint, id: id, isCollapsed: isCollapsed) { Text(verbatim: "▸ \(title)") }
    }
}
