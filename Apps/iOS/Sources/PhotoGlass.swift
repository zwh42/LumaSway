import SwiftUI

extension Color {
    static let studioInk = Color(uiColor: .label)
    // Fine text often sits over an image-backed glass surface instead of plain white.
    static let studioDetail = studioInk.opacity(0.83)
    static let studioSurface = Color(uiColor: .secondarySystemBackground)
}

extension EnvironmentValues {
    var useOpaquePhotoControls: Bool { accessibilityReduceTransparency || colorSchemeContrast == .increased }
}

extension View {
    func photoGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(PhotoControlSurface(shape: shape, interactive: interactive))
    }
}

private struct PhotoControlSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @Environment(\.useOpaquePhotoControls) private var opaque

    func body(content: Content) -> some View {
        if opaque {
            content
                .background(Color(uiColor: .systemBackground), in: shape)
                .overlay {
                    shape.strokeBorder(Color.studioInk.opacity(0.52), lineWidth: 1)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
        } else {
            content.glassEffect(.regular.interactive(interactive), in: shape)
        }
    }
}

/// Extends the displayed preview beneath the controls. The photo canvas renders its own unmodified frame.
struct PhotoBackdrop: View {
    let image: CGImage
    var orientation: Image.Orientation = .up
    @Environment(\.useOpaquePhotoControls) private var opaque

    var body: some View {
        GeometryReader { geometry in
            if opaque {
                Color.studioSurface
            } else {
                Image(decorative: image, scale: 1, orientation: orientation)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .blur(radius: 42, opaque: true)
                    .saturation(0.68)
                    .overlay {
                        LinearGradient(colors: [.white.opacity(0.82), .white.opacity(0.25), .white.opacity(0.59)],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
