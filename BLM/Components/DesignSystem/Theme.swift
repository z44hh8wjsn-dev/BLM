import SwiftUI

/// The app's monochrome palette. Everything in the interface is built from these neutrals.
/// The only colour is the voice bubble's internal light, which follows the reference video.
/// Shared layout constants.
enum Layout {
    /// Room kept clear on the trailing edge so an AssistiveTouch button docked there does not cover controls.
    static let assistiveTouchInset: CGFloat = 56
}

enum Palette {
    static let black = Color.black
    static let charcoal = Color(white: 0.07)
    static let graphite = Color(white: 0.22)
    static let secondaryText = Color.white.opacity(0.55)
    static let silver = Color(white: 0.78)
    static let frost = Color(white: 0.95)
}

extension View {
    /// Liquid Glass surface: a thin material, a faint specular sheen along the top edge,
    /// and one hairline border that is brighter at the top-left. Use it on panels and floating
    /// controls only. Do not stack it on every element.
    func liquidGlass(cornerRadius: CGFloat = 22) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background {
                shape
                    .fill(.ultraThinMaterial)
                    .overlay(
                        shape.fill(
                            LinearGradient(colors: [.white.opacity(0.09), .clear],
                                           startPoint: .top, endPoint: .center)))
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 0.75))
    }
}
