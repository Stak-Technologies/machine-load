import SwiftUI

/// The mod's memory section (`memorySection()` in hooks/register.tsx), nested in the This Mac tile when `diagnoseSystem` finds something.
struct DiagnosisSection: View {
    let diagnosis: Diagnosis
    let pendingStop: Int?
    let notice: String?
    let isDemo: Bool
    @Binding var isCollapsed: Bool
    let onStop: (Holder) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TileHeader(title: diagnosis.headline, hint: "Shows or hides the diagnosis in detail", id: "diagnosisToggle", isCollapsed: $isCollapsed)
            if !isCollapsed {
                Text(verbatim: diagnosis.detail).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("diagnosisDetail")
                ForEach(diagnosis.holders, id: \.pid) { holder in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: holder.label)
                            Text(verbatim: "\(holder.session) · \(toFixed(holder.memMb / 1024, 1)) GB")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if holder.isStoppable && !isDemo {
                            Button(pendingStop == holder.pid ? "Press again to stop" : "Stop") { onStop(holder) }
                                .accessibilityIdentifier("stop.\(holder.pid)")
                        }
                    }
                }
                if let notice {
                    Text(verbatim: notice).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("stopNotice")
                }
            }
        }
        .tile()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diagnosis")
    }
}
