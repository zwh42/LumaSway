import SwiftUI

/// A small template glyph shared by the Agent button, panel and menu.
public struct AgentRobotIcon: View {
    private let size: CGFloat

    public init(size: CGFloat = 18) { self.size = size }

    public var body: some View {
        ZStack {
            RobotOutline()
                .stroke(style: StrokeStyle(lineWidth: size * 0.083, lineCap: .round, lineJoin: .round))
            ForEach([-1, 1], id: \.self) { side in
                Capsule()
                    .frame(width: size * 0.103, height: size * 0.158)
                    .offset(x: CGFloat(side) * size * 0.147, y: size * 0.038)
            }
            Circle()
                .frame(width: size * 0.148, height: size * 0.148)
                .offset(y: -size * 0.394)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    #if os(macOS)
    // AppKit menus require an image to keep the icon visible next to a keyboard shortcut.
    public static let menuImage: NSImage = {
        let renderer = ImageRenderer(content: AgentRobotIcon(size: 16))
        renderer.scale = 3
        let image = renderer.nsImage ?? NSImage(size: NSSize(width: 16, height: 16))
        image.isTemplate = true
        return image
    }()
    #endif
}

private struct RobotOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 3.2, y: 6, width: 17.6, height: 15.4),
                            cornerSize: CGSize(width: 4.5, height: 4.5))
        path.move(to: CGPoint(x: 12, y: 2.6))
        path.addLine(to: CGPoint(x: 12, y: 6))
        for x in [1.1, 22.9] {
            path.move(to: CGPoint(x: x, y: 12))
            path.addLine(to: CGPoint(x: x, y: 15.2))
        }
        path.move(to: CGPoint(x: 9.6, y: 17.2))
        path.addQuadCurve(to: CGPoint(x: 14.4, y: 17.2), control: CGPoint(x: 12, y: 18.8))
        return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}
