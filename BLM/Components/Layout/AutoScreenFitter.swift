import SwiftUI

/// Keeps the app canvas edge-to-edge while individual screens retain their own safe-area-aware controls.
struct AutoScreenFitter<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                ZStack {
                    Color.black
                    RadialGradient(
                        colors: [Color(red: 0.12, green: 0.17, blue: 0.25).opacity(0.72), .clear],
                        center: .topTrailing,
                        startRadius: 8,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.9
                    )
                    RadialGradient(
                        colors: [Color(red: 0.08, green: 0.13, blue: 0.20).opacity(0.62), .clear],
                        center: .bottomLeading,
                        startRadius: 0,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.78
                    )
                }
                .ignoresSafeArea()
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}
