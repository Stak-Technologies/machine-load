import SwiftUI

/// The mod's diagnosis box (`diagnosis()` in hooks/register.tsx), shown under the meter box when `diagnoseSystem` finds something.
struct DiagnosisBox: View {
    let diagnosis: Diagnosis
    let pendingStop: Int?
    let notice: String?
    let isDemo: Bool
    let onStop: (Holder) -> Void

    var body: some View {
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("diagnosis")
    }
}
