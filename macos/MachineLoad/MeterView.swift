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

/// The mod's meter box (`meters()` in hooks/register.tsx): processor, memory and graphics with bars.
struct MeterBox: View {
    let snap: Snapshot
    private static let barWidth: CGFloat = 110

    var body: some View {
        let rows = meters(snap)
        let worst = worstTone(rows)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.label) { meter in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(meter.label).fontWeight(.medium)
                        Text(verbatim: meter.note).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            .accessibilityIdentifier("meterNote.\(meter.label)")
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: pct(meter.value)).fontWeight(.semibold).monospacedDigit()
                        .foregroundStyle(meter.tone == .calm ? Color.primary : meter.tone.color)
                        .accessibilityIdentifier("meter.\(meter.label)")
                    bar(meter)
                }
            }
            Text(verbatim: "\(snap.cores) cores, \(snap.runnable) programs running right now")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).accessibilityIdentifier("meterFooter")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(worst?.color ?? Color(nsColor: .separatorColor)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meters")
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
