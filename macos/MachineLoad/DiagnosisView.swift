import SwiftUI

/// The mod's diagnosis box (`diagnosis()` in hooks/register.tsx), shown under the meter box when `diagnoseSystem` finds something.
struct DiagnosisBox: View {
    let diagnosis: Diagnosis
    let pendingStop: Int?
    let notice: String?
    let isDemo: Bool
    @Binding var isCollapsed: Bool
    let onStop: (Holder) -> Void

    var body: some View {
        Group {
            if isCollapsed {
                Button { isCollapsed = false } label: {
                    Text(verbatim: "▸ \(diagnosis.headline)")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(diagnosis.headline)
                .accessibilityHint("Shows the diagnosis in detail")
                .accessibilityIdentifier("diagnosisExpand")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: diagnosis.headline).fontWeight(.medium).accessibilityIdentifier("diagnosisHeadline")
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
                    HStack {
                        Spacer()
                        Button("Collapse") { isCollapsed = true }
                            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                            .accessibilityIdentifier("diagnosisCollapse")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diagnosis")
    }
}
