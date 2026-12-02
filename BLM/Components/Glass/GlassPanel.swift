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

/// Near-black base with a slowly drifting blue-violet glow and a halftone dot field at the bottom,
/// matching the chat backdrop in the reference recordings.
struct AmbientBackground: View {
    var accent: Color = .cyan
    @State private var drift = false

    var body: some View {
        ZStack {
            Color(red: 0.015, green: 0.017, blue: 0.03)
            RadialGradient(colors: [accent.opacity(0.16), .clear], center: .topTrailing,
                           startRadius: 5, endRadius: 620)
                .scaleEffect(drift ? 1.08 : 0.94)
            RadialGradient(colors: [Color(red: 0.42, green: 0.36, blue: 1.0).opacity(0.26), .clear],
                           center: .bottom, startRadius: 5, endRadius: 720)
                .scaleEffect(drift ? 0.96 : 1.06)
            VStack {
                Spacer()
                HalftoneDots(color: Color(red: 0.62, green: 0.56, blue: 1.0))
                    .frame(height: 420)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drift = true }
        }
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
