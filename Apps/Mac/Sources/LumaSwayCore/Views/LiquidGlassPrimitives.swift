import SwiftUI

/// Groups neighboring Liquid Glass controls so macOS 26+ renders optical blending,
/// specular refraction, and fluid morphing between adjacent glass surfaces.
public struct LiquidGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    public var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

/// Applies native Apple Liquid Glass (`glassEffect`) on macOS 26+ with a specular
/// translucent material fallback on macOS 15.
public struct LiquidGlassShapeModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            if let tint {
                content.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
            } else {
                content.glassEffect(.regular.interactive(interactive), in: shape)
            }
        } else {
            content
                .background {
                    if reduceTransparency {
                        shape.fill(Color(nsColor: .windowBackgroundColor))
                    } else {
                        ZStack {
                            shape.fill(.ultraThinMaterial)
                            if let tint {
                                shape.fill(tint.opacity(0.18))
                            }
                        }
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.32),
                                Color.white.opacity(0.10),
                                Color.white.opacity(0.05)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
                }
                .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
        }
    }
}

public extension View {
    func liquidGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(LiquidGlassShapeModifier(shape: Capsule(), tint: tint, interactive: interactive))
    }

    func liquidGlassRect(
        cornerRadius: CGFloat = 16,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(
            LiquidGlassShapeModifier(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                tint: tint,
                interactive: interactive
            )
        )
    }

    @ViewBuilder
    func liquidGlassProminentButton(tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            if let tint {
                self.buttonStyle(.glassProminent).tint(tint)
            } else {
                self.buttonStyle(.glassProminent)
            }
        } else {
            if let tint {
                self.buttonStyle(.borderedProminent).tint(tint)
            } else {
                self.buttonStyle(.borderedProminent)
            }
        }
    }

    @ViewBuilder
    func liquidGlassSecondaryButton(tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            if let tint {
                self.buttonStyle(.glass).tint(tint)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if let tint {
                self.buttonStyle(.bordered).tint(tint)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }
}

/// Crisp Apple-style keyboard shortcut keycap indicator (`P`, `↑`, `X`, `↓`, `→`).
public struct LiquidGlassKeycap: View {
    let text: String
    let active: Bool

    public init(_ text: String, active: Bool = false) {
        self.text = text
        self.active = active
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(active ? StudioStyle.onTint.opacity(0.24) : Color.primary.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(active ? StudioStyle.onTint.opacity(0.35) : Color.primary.opacity(0.16), lineWidth: 0.6)
            )
            .foregroundStyle(active ? StudioStyle.onTint : .secondary)
    }
}

/// Review actions use a monochrome selection, a symbol, a label and optional keycaps.
public struct LiquidGlassReviewActionButton: View {
    let title: String
    let subtitle: String?
    let symbolName: String
    let activeSymbolName: String
    let keycaps: [String]
    let isActive: Bool
    let isLarge: Bool
    let action: () -> Void

    @State private var isHovering = false

    public init(
        title: String,
        subtitle: String? = nil,
        symbolName: String,
        activeSymbolName: String,
        keycaps: [String],
        // Preserve the original call signature. All marks now share the studio palette.
        accentColor _: Color,
        isActive: Bool,
        isLarge: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.activeSymbolName = activeSymbolName
        self.keycaps = keycaps
        self.isActive = isActive
        self.isLarge = isLarge
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: isLarge ? 10 : 7) {
                Image(systemName: isActive ? activeSymbolName : symbolName)
                    .font(.system(size: isLarge ? 22 : 16, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(isActive ? StudioStyle.onTint : .primary)
                    .contentTransition(.symbolEffect(.replace))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: isLarge ? 14 : 12, weight: .semibold))
                        .foregroundStyle(isActive ? StudioStyle.onTint : .primary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10))
                            .foregroundStyle(isActive ? StudioStyle.onTint.opacity(0.84) : .secondary)
                    }
                }

                if !keycaps.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(keycaps, id: \.self) { cap in
                            LiquidGlassKeycap(cap, active: isActive)
                        }
                    }
                    .padding(.leading, 2)
                }
            }
            .padding(.horizontal, isLarge ? 18 : 13)
            .padding(.vertical, isLarge ? 11 : 9)
            .frame(minHeight: isLarge ? 52 : 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(isActive ? StudioStyle.tint : .clear, in: Capsule())
        .liquidGlassCapsule(tint: isHovering ? StudioStyle.tint.opacity(0.12) : nil, interactive: true)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .scaleEffect(isHovering ? 1.03 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isHovering)
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isActive)
        .onHover { hovering in
            isHovering = hovering
        }
    }
}
