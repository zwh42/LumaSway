import SwiftUI

/// Keep the row centered on the picture. Scale the hit targets with the symbols,
/// allowing room for five separate stars even in the narrowest review window.
struct PhotoMarkLayout {
    let diameter: CGFloat
    let inset: CGFloat
    let starWidth: CGFloat
    // Only the visible circles and capsule shrink. Keep the full hit areas.
    var faceDiameter: CGFloat { diameter * 0.84 }
    var iconSize: CGFloat { faceDiameter * 0.53 }
    var starSize: CGFloat { min(iconSize * 0.92, starWidth * 0.61) }

    init(width: CGFloat, previewScale: CGFloat? = nil) {
        let width = max(LibraryGridLayout.minimumEdge, width)
        inset = min(14, width * 0.026)
        if let scale = previewScale {
            // At very high zoom keep the controls out of the central detail.
            let fitted = min(54, 38 + width * 0.016)
            diameter = min(88, width * 0.18, fitted * pow(scale, 0.4))
        } else {
            diameter = min(64, 30 + (width - LibraryGridLayout.minimumEdge) * 0.075)
        }
        let available = width - 2 * (inset + diameter) - 16
        starWidth = min(diameter * 0.72, available / 5)
    }
}

enum PhotoMarkInk {
    // The backing stays pale in both appearances.
    static let red = Color(red: 0.87, green: 0.12, blue: 0.20)
    static let gold = Color(red: 1, green: 0.76, blue: 0.04)
    static let goldEdge = Color(red: 0.69, green: 0.43, blue: 0.02)
    static let outline = Color(white: 0.35)
}

/// Use a clock on the marked bin to distinguish it from the final disk action.
struct PendingDeletionClock: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "clock")
            .font(.system(size: max(9, size * 0.66), weight: .bold))
            .padding(size * 0.055)
            .background(.white, in: Circle())
            .foregroundStyle(PhotoMarkInk.red)
            .offset(x: size * 0.18, y: size * 0.10)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct PhotoMarkStyle: ButtonStyle {
    enum Kind { case pick, deletion }

    let layout: PhotoMarkLayout
    let kind: Kind
    let active: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let animate = active && !reduceMotion
        let isPick = kind == .pick
        return configuration.label
            .font(.system(size: layout.iconSize, weight: .medium))
            .foregroundStyle(kind == .deletion || active ? PhotoMarkInk.red : PhotoMarkInk.outline)
            .overlay(alignment: .bottomTrailing) {
                if kind == .deletion && active { PendingDeletionClock(size: layout.iconSize) }
            }
            .keyframeAnimator(initialValue: 0.0, trigger: active) { icon, phase in
                let motion = animate ? phase : 0
                icon.scaleEffect(1 + motion * (isPick ? 0.24 : 0.08))
                    .rotationEffect(.degrees(!isPick ? -14 * motion : 0), anchor: .bottom)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.12)
                CubicKeyframe(-0.26, duration: 0.13)
                CubicKeyframe(0, duration: 0.13)
            }
            .frame(width: layout.faceDiameter, height: layout.faceDiameter)
            .photoControlSurface(height: layout.faceDiameter)
            .frame(width: layout.diameter, height: layout.diameter)
            .contentShape(Circle())
            .opacity(!enabled ? 0.46 : configuration.isPressed ? 0.7 : 1)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

extension View {
    /// A pale backing gives outline symbols contrast on both dark and bright photographs.
    func photoControlSurface(height: CGFloat) -> some View {
        background {
            Capsule()
                .fill(.white.opacity(0.90))
                .overlay(Capsule().strokeBorder(.white.opacity(0.76)))
                .frame(height: height)
                .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
        }
    }
}
