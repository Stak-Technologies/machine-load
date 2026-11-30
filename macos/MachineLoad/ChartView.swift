import AppKit
import Charts
import SwiftUI

extension Tone {
    var color: Color { Color(nsColor: nsColor) }
    var nsColor: NSColor {
        switch self {
        case .calm: .systemGreen
        case .busy: .systemOrange
        case .overloaded: .systemRed
        }
    }
}

private func dynamic(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
}

/// Same scale and colours as `chart()` in hooks/register.tsx.
struct ChartView: View {
    let snap: Snapshot

    var body: some View {
        let first = snap.history.first?.at ?? snap.at
        let top = max(Double(snap.cores) * 1.2, snap.history.map(\.load).max() ?? 0) * 1.05
        Chart {
            RuleMark(y: .value("Cores", Double(snap.cores)))
                .foregroundStyle(dynamic(light: NSColor(red: 0x8a / 255, green: 0x8f / 255, blue: 0x98 / 255, alpha: 1),
                                         dark: NSColor(red: 0x5c / 255, green: 0x62 / 255, blue: 0x70 / 255, alpha: 1)))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text(verbatim: "\(snap.cores) cores = full").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            ForEach(snap.history, id: \.at) { point in
                LineMark(x: .value("Time", point.at), y: .value("Load", point.load))
                    .foregroundStyle(dynamic(light: NSColor(red: 0x3b / 255, green: 0x6f / 255, blue: 0xd4 / 255, alpha: 1),
                                             dark: NSColor(red: 0x7a / 255, green: 0xa2 / 255, blue: 0xf7 / 255, alpha: 1)))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: first...max(first + 1, snap.at))
        .chartYScale(domain: 0...top)
        .frame(width: 340, height: 96)
        .accessibilityElement()
        .accessibilityIdentifier("chart")
        .accessibilityLabel("Load over the last \(jsRound((snap.at - first) / 60000)) minutes, now \(formatLoad(snap.load1)), against \(snap.cores) cores")
    }
}
