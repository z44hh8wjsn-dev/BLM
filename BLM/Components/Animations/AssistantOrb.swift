import SwiftUI

/// The BLM orb. It breathes when idle, speeds up while the model is working, and pulses while listening.
struct AssistantOrb: View {
    enum Mode: Equatable { case idle, working, listening, speaking }

    var mode: Mode = .idle
    var size: CGFloat = 120
    var accent: Color = .white

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false
    @State private var spin = false

    private var breathDuration: Double {
        switch mode {
        case .idle: return 3.6
        case .working: return 1.1
        case .listening, .speaking: return 0.7
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [accent.opacity(0.35), .clear], center: .center,
                                     startRadius: size * 0.2, endRadius: size * 0.9))
                .frame(width: size * 1.7, height: size * 1.7)
                .scaleEffect(breathing ? 1.06 : 0.94)
                .blur(radius: 6)

            Circle()
                .strokeBorder(
                    AngularGradient(colors: [accent, .white.opacity(0.18), .white.opacity(0.55), accent], center: .center),
                    lineWidth: 1.5)
                .frame(width: size * 1.12, height: size * 1.12)
                .rotationEffect(.degrees(spin ? 360 : 0))
                .opacity(0.7)

            Image("AppMark")
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                .scaleEffect(breathing ? 1.03 : 0.98)
                .shadow(color: accent.opacity(0.35), radius: breathing ? 26 : 14)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true), value: breathing)
        .onAppear { start() }
        .onChange(of: mode) { _, _ in start() }
        .accessibilityHidden(true)
    }

    private func start() {
        guard !reduceMotion else { breathing = false; spin = false; return }
        breathing = false
        spin = false
        withAnimation(.easeInOut(duration: breathDuration).repeatForever(autoreverses: true)) { breathing = true }
        withAnimation(.linear(duration: mode == .working ? 3 : 14).repeatForever(autoreverses: false)) { spin = true }
    }
}
