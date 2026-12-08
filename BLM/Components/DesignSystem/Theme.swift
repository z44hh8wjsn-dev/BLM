import SwiftUI

/// The app's monochrome palette. Everything in the interface is built from these neutrals.
/// The only colour is the voice bubble's internal light, which follows the reference video.
enum Palette {
    static let black = Color.black
    static let charcoal = Color(white: 0.07)
    static let graphite = Color(white: 0.22)
    static let secondaryText = Color.white.opacity(0.55)
    static let silver = Color(white: 0.78)
    static let frost = Color(white: 0.95)
}

extension View {
    /// Always-on Auto Aim: enlarge button hit regions invisibly, without changing their artwork.
    func autoAimTarget(minimumSize: CGFloat = 56) -> some View {
        self
            .frame(minWidth: minimumSize, minHeight: minimumSize)
            .contentShape(Rectangle())
    }

    /// Uses Apple's native Liquid Glass on iOS 26 and later. Older systems receive a
    /// restrained material fallback, with no dependency on APIs newer than iOS 17.
    @ViewBuilder
    func liquidGlass(cornerRadius: CGFloat = 22, interactive: Bool = false) -> some View {
        liquidGlass(
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            interactive: interactive
        )
    }

    /// Shape-based version for circular controls, capsules and the sidebar surface.
    @ViewBuilder
    func liquidGlass<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self
                .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
                .glassEffectTransition(.materialize)
        } else {
            self
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            shape.fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.075), .clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                        }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.20), .white.opacity(0.045)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.7
                    )
                }
        }
    }

    /// Gives a selected glass shape a stable identity so SwiftUI can morph it inside
    /// a GlassEffectContainer. The older-system fallback uses matched geometry.
    @ViewBuilder
    func liquidGlassMorph<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            self
                .glassEffectID(id, in: namespace)
                .glassEffectTransition(.matchedGeometry)
        } else {
            self.matchedGeometryEffect(id: id, in: namespace)
        }
    }

    /// Prefer the system's own glass button style on current OS versions.
    @ViewBuilder
    func adaptiveGlassButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass).autoAimTarget()
        } else {
            self.buttonStyle(SystemFallbackGlassButtonStyle()).autoAimTarget()
        }
    }

    @ViewBuilder
    func adaptiveProminentGlassButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent).autoAimTarget()
        } else {
            self.buttonStyle(SystemFallbackGlassButtonStyle())
        }
    }
}

/// Small fallback press response for older iPadOS releases. No Apple-private APIs are used.
private struct SystemFallbackGlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Groups nearby native glass controls so SwiftUI can blend and morph their shapes.
struct SystemGlassContainer<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat = 18, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
