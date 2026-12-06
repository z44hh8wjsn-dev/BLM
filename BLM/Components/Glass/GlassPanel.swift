import SwiftUI

/// Quiet content surface. Interactive controls use the native Liquid Glass system separately.
struct GlassPanel<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.045))
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.075), lineWidth: 0.7)
            }
    }
}

/// Near-black base with a slowly drifting blue-violet glow and a halftone dot field at the bottom,
/// matching the chat backdrop in the reference recordings.
struct AmbientBackground: View {
    var accent: Color = .white
    @State private var drift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color(red: 0.015, green: 0.017, blue: 0.03)
            RadialGradient(colors: [accent.opacity(0.16), .clear], center: .topTrailing,
                           startRadius: 5, endRadius: 620)
                .scaleEffect(drift ? 1.08 : 0.94)
            RadialGradient(colors: [Color.white.opacity(0.10), .clear],
                           center: .bottom, startRadius: 5, endRadius: 720)
                .scaleEffect(drift ? 0.96 : 1.06)
            VStack {
                Spacer()
                HalftoneDots(color: .white.opacity(0.55))
                    .frame(height: 420)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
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
                .font(.system(size: 11, weight: .semibold)).tracking(1.6)
                .foregroundStyle(Palette.silver)
            Text(title)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondaryText)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .leading)))
    }
}
