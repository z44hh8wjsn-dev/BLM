import SwiftUI

/// Reusable Liquid Glass surface for cards, panels and grouped information.
struct GlassPanel<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var padding: CGFloat = 18
    var tint: Color = .white
    var interactive = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.white.opacity(0.025))
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.105),
                                    Color.clear,
                                    tint.opacity(0.045)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .liquidGlass(cornerRadius: cornerRadius, interactive: interactive)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.30),
                                tint.opacity(0.17),
                                Color.white.opacity(0.045)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.38), .white.opacity(0.12), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1)
                    .padding(.horizontal, cornerRadius * 0.72)
                    .padding(.top, 1)
                    .allowsHitTesting(false)
            }
            .overlay {
                if interactive {
                    FlowingGlow(cornerRadius: max(8, cornerRadius - 1), isActive: true)
                        .padding(1)
                }
            }
            .shadow(color: tint.opacity(interactive ? 0.12 : 0.0), radius: interactive ? 22 : 0, x: 0, y: 8)
            .shadow(color: .black.opacity(0.18), radius: 16, x: 0, y: 8)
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
