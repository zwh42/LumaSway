import SwiftUI

extension Color {
    static let studioInk = Color(uiColor: .label)
    static let studioSurface = Color(uiColor: .secondarySystemBackground)
}

extension View {
    func photoGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        glassEffect(.regular.interactive(interactive), in: shape)
    }

    @ViewBuilder
    func libraryGlassButton(prominent: Bool = false) -> some View {
        if prominent { buttonStyle(.glassProminent) }
        else { buttonStyle(.glass) }
    }
}

/// Extends the displayed preview beneath the controls. The photo canvas renders its own unmodified frame.
struct PhotoBackdrop: View {
    let image: CGImage
    var orientation: Image.Orientation = .up

    var body: some View {
        GeometryReader { geometry in
            Image(decorative: image, scale: 1, orientation: orientation)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .blur(radius: 42, opaque: true)
                .overlay {
                    LinearGradient(colors: [.white.opacity(0.62), .white.opacity(0.20), .white.opacity(0.38)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
