import AppKit
import SwiftUI

private func hex(_ rgb: Int) -> NSColor {
    NSColor(red: CGFloat(rgb >> 16 & 0xff) / 255, green: CGFloat(rgb >> 8 & 0xff) / 255, blue: CGFloat(rgb & 0xff) / 255, alpha: 1)
}

/// Bar colours from `TONE_FILL` in hooks/register.tsx, light then dark.
private extension Tone {
    var barColor: Color {
        switch self {
        case .calm: dynamic(light: hex(0x2f9e5b), dark: hex(0x4cc38a))
        case .busy: dynamic(light: hex(0xc98a12), dark: hex(0xe5b341))
        case .overloaded: dynamic(light: hex(0xd64545), dark: hex(0xf07070))
        }
    }
}

/// The mod's This Mac tile (`meters()` in hooks/register.tsx): processor, memory and graphics with bars, or one line of
/// figures when closed, with the memory diagnosis nested inside when there is one. A ⚠ shows at the right while it is closed.
struct MeterBox: View {
    let snap: Snapshot
    let diagnosis: Diagnosis?
    let pendingStop: Int?
    let notice: String?
    let isDemo: Bool
    @Binding var isCollapsed: Bool
    @Binding var isDiagnosisCollapsed: Bool
    let onStop: (Holder) -> Void
    private static let barWidth: CGFloat = 110

    var body: some View {
        let rows = meters(snap)
        let worst = worstTone(rows)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TileHeader(title: "This Mac", accessibilityTitle: isCollapsed ? rows.map { "\($0.label) \(pct($0.value))" }.joined(separator: ", ") : "This Mac",
                           hint: "Shows or hides processor, memory and graphics in detail", id: "metersToggle", isCollapsed: $isCollapsed) {
                    HStack(spacing: 18) {
                        Text(verbatim: "▸")
                        ForEach(rows, id: \.label) { meter in
                            HStack(spacing: 4) { Text(meter.label); figure(meter) }
                        }
                    }
                }
                if diagnosis != nil {
                    Text(verbatim: "⚠").fontWeight(.semibold).foregroundStyle(Tone.busy.color).accessibilityLabel("Memory is under pressure")
                        .accessibilityIdentifier("metersAlert")
                }
            }
            if !isCollapsed {
                ForEach(rows, id: \.label) { meter in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(meter.label).fontWeight(.medium)
                            Text(verbatim: meter.note).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                                .accessibilityIdentifier("meterNote.\(meter.label)")
                        }
                        Spacer(minLength: 8)
                        figure(meter).accessibilityIdentifier("meter.\(meter.label)")
                        bar(meter)
                    }
                }
                Text(verbatim: "\(snap.cores) cores, \(snap.runnable) programs running right now")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary).accessibilityIdentifier("meterFooter")
                if let diagnosis {
                    DiagnosisSection(diagnosis: diagnosis, pendingStop: pendingStop, notice: notice, isDemo: isDemo,
                                     isCollapsed: $isDiagnosisCollapsed, onStop: onStop)
                }
            }
        }
        .tile(border: worst?.color)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meters")
    }

    private func figure(_ meter: Meter) -> some View {
        Text(verbatim: pct(meter.value)).fontWeight(.semibold).monospacedDigit()
            .foregroundStyle(meter.tone == .calm ? Color.primary : meter.tone.color)
    }

    private func bar(_ meter: Meter) -> some View {
        let width = { (share: Double) in Self.barWidth * share / 100 }
        return ZStack(alignment: .leading) {
            Capsule().fill(dynamic(light: hex(0xe3e5e8), dark: hex(0x3a3f47)))
            HStack(spacing: 0) {
                Capsule().fill(meter.tone.barColor).frame(width: width(meter.own))
                Rectangle().fill(meter.tone.barColor.opacity(0.45)).frame(width: width(meter.system))
            }
        }
        .frame(width: Self.barWidth, height: 6)
        .accessibilityHidden(true)
    }
}
