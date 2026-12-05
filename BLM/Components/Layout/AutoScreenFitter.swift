import SwiftUI

/// Fits the whole app to the window it is given. When the window is at least the layout's minimum size,
/// content simply fills it at full scale. When the window is smaller, such as a narrow split view or a
/// resized LiveContainer window, content is laid out at the minimum size and scaled down to fit,
/// so nothing is cut off at the edges. Scaling never goes below `minimumScale`.
struct AutoScreenFitter<Content: View>: View {
    /// The smallest size the layout is designed for. Windows at or above this size are not scaled.
    static var designSize: CGSize { CGSize(width: 760, height: 560) }
    static var minimumScale: CGFloat { 0.5 }

    @ViewBuilder var content: Content

    /// The scale that makes the design size fit a window. Returns 1 when the window is large enough.
    static func scale(for window: CGSize) -> CGFloat {
        guard window.width > 0, window.height > 0 else { return 1 }
        let fit = min(window.width / designSize.width, window.height / designSize.height)
        return min(1, max(minimumScale, fit))
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = Self.scale(for: proxy.size)
            // Below full scale, lay content out at the design size and scale it. Otherwise fill the window.
            let layoutSize = scale < 1 ? Self.designSize : proxy.size
            content
                .frame(width: layoutSize.width, height: layoutSize.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: layoutSize.width * scale, height: layoutSize.height * scale, alignment: .topLeading)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
    }
}
