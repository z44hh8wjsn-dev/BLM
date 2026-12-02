import SwiftUI

/// Translucent floating surface with a subtle highlight border.
struct GlassPanel<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 1))
    }
}

/// Deep navy base with two soft accent lights. Cheap to draw, so it stays smooth on A16.
struct AmbientBackground: View {
    var accent: Color = .cyan

    var body: some View {
        ZStack {
            Color(red: 0.025, green: 0.035, blue: 0.055)
            RadialGradient(colors: [accent.opacity(0.14), .clear], center: .topTrailing,
                           startRadius: 5, endRadius: 560)
            RadialGradient(colors: [Color.blue.opacity(0.10), .clear], center: .bottomLeading,
                           startRadius: 5, endRadius: 520)
        }
        .ignoresSafeArea()
    }
}

struct PageHeader: View {
    let eyebrow: String
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(eyebrow.uppercased())
                .font(.system(size: 10, weight: .bold)).tracking(2)
                .foregroundStyle(.tint)
            Text(title)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .transition(.opacity.combined(with: .move(edge: .leading)))
    }
}
