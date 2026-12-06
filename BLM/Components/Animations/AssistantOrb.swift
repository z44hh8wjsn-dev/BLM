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

/// Small living version of the BLM mark for setup and in-app branding.
/// The installed Home Screen icon remains static because iPadOS does not support animated app icons.
struct AnimatedBrandMark: View {
    var size: CGFloat = 96

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false
    @State private var orbiting = false

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [Color.cyan.opacity(0.22), Color.purple.opacity(0.12), .clear],
                    center: .center, startRadius: size * 0.12, endRadius: size * 0.78))
                .frame(width: size * 1.45, height: size * 1.45)
                .blur(radius: size * 0.12)
                .scaleEffect(breathing ? 1.08 : 0.92)

            Circle()
                .strokeBorder(
                    AngularGradient(colors: [
                        .cyan.opacity(0.12), .white.opacity(0.72), .purple.opacity(0.62),
                        .white.opacity(0.16), .cyan.opacity(0.12)
                    ], center: .center),
                    lineWidth: max(0.8, size * 0.012))
                .frame(width: size * 1.16, height: size * 1.16)
                .rotationEffect(.degrees(orbiting ? 360 : 0))
                .opacity(0.82)

            Image("AppMark")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(.white.opacity(0.26), lineWidth: 0.8)
                }
                .scaleEffect(breathing ? 1.025 : 0.975)
                .shadow(color: .cyan.opacity(0.18), radius: breathing ? size * 0.2 : size * 0.1)
        }
        .frame(width: size * 1.22, height: size * 1.22)
        .onAppear(perform: startAnimation)
        .onChange(of: reduceMotion) { _, _ in startAnimation() }
        .accessibilityHidden(true)
    }

    private func startAnimation() {
        guard !reduceMotion else {
            breathing = false
            orbiting = false
            return
        }
        withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
            breathing = true
        }
        withAnimation(.linear(duration: 18).repeatForever(autoreverses: false)) {
            orbiting = true
        }
    }
}
