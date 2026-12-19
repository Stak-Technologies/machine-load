import SwiftUI

/// The mod's idle tile (`idleBox()` in hooks/register.tsx), shown under the This Mac tile when sessions have sat idle.
struct IdleBox: View {
    let idle: [IdleSession]
    let chats: [CodexChat]
    let pendingStop: Int?
    let notice: String?
    let isDemo: Bool
    @Binding var isCollapsed: Bool
    let onStop: (IdleSession) -> Void

    var body: some View {
        let headline = idleHeadline(idle, chats: chats.count)
        VStack(alignment: .leading, spacing: 8) {
            TileHeader(title: headline, hint: "Shows or hides the idle sessions", id: "idleToggle", isCollapsed: $isCollapsed)
            if !isCollapsed {
                if !idle.isEmpty {
                    Text("Each open session keeps a program running. Stopping one frees its memory and keeps its history; sending it a message starts it again.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(idle, id: \.pid) { session in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: session.name)
                            Text(verbatim: "\(session.folder) · idle \(formatIdle(session.idleSec)) · \(Int(session.memMb)) MB")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                .accessibilityIdentifier("idleDetail.\(session.pid)")
                        }
                        Spacer(minLength: 8)
                        if !isDemo {
                            Button(pendingStop == session.pid ? "Press again to stop" : "Stop") { onStop(session) }
                                .accessibilityIdentifier("stopIdle.\(session.pid)")
                        }
                    }
                }
                if !chats.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Codex chats").fontWeight(.medium)
                        Text("Saved chats with no program of their own, so there is nothing to stop.")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach(chats, id: \.id) { chat in
                            Text(verbatim: "\(chat.name) · last used \(formatIdle(chat.idleSec)) ago")
                                .font(.caption).monospacedDigit()
                                .accessibilityIdentifier("codexChat.\(chat.id)")
                        }
                    }
                }
                if let notice {
                    Text(verbatim: notice).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("idleNotice")
                }
            }
        }
        .tile()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("idle")
    }
}
