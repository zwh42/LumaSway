import SwiftUI

enum StudioStyle {
    // A restrained accent outside the color-critical canvas.
    static let tint = Color(nsColor: NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return NSColor(srgbRed: 0.66, green: 0.81, blue: 0.72, alpha: 1)
        }
        return NSColor(srgbRed: 0.19, green: 0.39, blue: 0.32, alpha: 1)
    })
    static let modelSymbol = "cpu"
    static let heading = Font.system(.title2, design: .serif).weight(.medium)
}

/// Native material over a very light wash, with a solid accessible equivalent.
struct StudioSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                SidebarMaterial()
                LinearGradient(colors: [StudioStyle.tint.opacity(0.09), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
