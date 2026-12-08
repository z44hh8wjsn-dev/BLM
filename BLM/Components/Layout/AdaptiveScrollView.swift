import SwiftUI

/// A scrollable page container that uses the actual window size instead of assuming a
/// portrait-oriented canvas. It keeps content centered on wide iPads and reduces margins
/// when the available window is short or narrow (including Stage Manager).
struct AdaptiveScrollView<Content: View>: View {
    private let maxContentWidth: CGFloat
    private let content: Content

    init(
        maxContentWidth: CGFloat = 1200,
        @ViewBuilder content: () -> Content
    ) {
        self.maxContentWidth = maxContentWidth
        self.content = content()
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let horizontalInset = min(28, max(12, width * 0.026))
            let verticalInset = height < 620
                ? CGFloat(10)
                : min(24, max(12, height * 0.024))

            ScrollView(.vertical) {
                content
                    .frame(maxWidth: maxContentWidth, alignment: .topLeading)
                    .padding(.horizontal, horizontalInset)
                    .padding(.vertical, verticalInset)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
