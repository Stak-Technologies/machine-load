import AppKit
import SwiftUI

@main
struct MachineLoadApp: App {
    @State private var store = Store()

    var body: some Scene {
        MenuBarExtra {
            PanelView().environment(store)
        } label: {
            MenuLabel().environment(store)
        }
        .menuBarExtraStyle(.window)

        Window("Machine load", id: "panel") {
            PanelView(isWindow: true).environment(store)
        }
        .defaultSize(width: 680, height: 760)
    }
}

private struct MenuLabel: View {
    @Environment(Store.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if let head = store.headline {
                Image(nsImage: dot(verdict(head.load1, head.cores).tone.nsColor))
                Text(verbatim: "Load \(formatLoad(head.load1))")
            } else {
                Text("Load …")
            }
        }
        // UI tests launch with -openPanelWindow YES: a menu bar panel has no window for them to drive until clicked.
        .onAppear {
            if UserDefaults.standard.bool(forKey: "openPanelWindow") { openWindow(id: "panel") }
        }
    }

    /// Menu bar labels are drawn as templates, which drops SwiftUI colours, so the dot is a non-template image.
    private func dot(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
