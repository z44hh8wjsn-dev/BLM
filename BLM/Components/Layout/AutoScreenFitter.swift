import SwiftUI

/// Keeps the app's root view inside the actual scene bounds.
/// It deliberately does not scale a fixed design canvas: SwiftUI's adaptive
/// layout can now respond to rotation, Stage Manager, Split View and resizing.
struct AutoScreenFitter<Content: View>: View {
    @ViewBuilder var content: Content

    static func sceneSize(for availableSize: CGSize) -> CGSize {
        CGSize(width: max(1, availableSize.width), height: max(1, availableSize.height))
    }

    var body: some View {
        GeometryReader { proxy in
            let size = Self.sceneSize(for: proxy.size)
            content
                .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
