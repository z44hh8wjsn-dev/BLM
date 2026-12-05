import SwiftUI

/// Makes the whole app fill the window it is given, in landscape or portrait.
///
/// The app is designed for the iPad screen size in each orientation. When the window is at least that
/// size, the layout is simply given the window's full size, so content fills it edge to edge.
/// When the window is smaller, the layout is given the window size divided by a uniform scale, then scaled
/// down by that same factor. The result always fills the window exactly, with nothing cut off and no band
/// left at any edge. The scale never goes below `minimumScale`.
struct AutoScreenFitter<Content: View>: View {
    /// Design size for a landscape window (iPad full screen, landscape).
    static var landscapeDesign: CGSize { CGSize(width: 1180, height: 820) }
    /// Design size for a portrait window (iPad full screen, portrait).
    static var portraitDesign: CGSize { CGSize(width: 820, height: 1180) }
    static var minimumScale: CGFloat { 0.5 }

    @ViewBuilder var content: Content

    /// The design size that applies to a window, chosen by its orientation.
    static func designSize(for window: CGSize) -> CGSize {
        window.width >= window.height ? landscapeDesign : portraitDesign
    }

    /// The uniform scale for a window. 1 means no scaling. Below 1, content is scaled down to fit.
    static func scale(for window: CGSize) -> CGFloat {
        guard window.width > 0, window.height > 0 else { return 1 }
        let design = designSize(for: window)
        let fit = min(window.width / design.width, window.height / design.height)
        return min(1, max(minimumScale, fit))
    }

    var body: some View {
        GeometryReader { proxy in
            let window = proxy.size
            let scale = Self.scale(for: window)
            // Lay out in unscaled units so that, after scaling, the content measures exactly the window.
            let layout = CGSize(width: window.width / scale, height: window.height / scale)
            content
                .frame(width: layout.width, height: layout.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: window.width, height: window.height, alignment: .topLeading)
        }
    }
}
