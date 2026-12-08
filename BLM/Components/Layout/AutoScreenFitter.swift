import SwiftUI

/// Gives the app the full window, in any orientation and on any iPhone or iPad size.
///
/// Earlier versions shrank the whole interface to fit a fixed iPad design size. That made iPhone layouts
/// unreadable, so scaling is removed. Each screen now lays itself out from the space it is given, with
/// safe areas and the keyboard handled by SwiftUI.
struct AutoScreenFitter<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}
