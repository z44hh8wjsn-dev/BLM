import SwiftUI

/// Voice-mode identity animation built from the transparent glass-sphere cutout
/// of the BLM app mark. A spectral orbit circles the sphere while the sphere
/// slowly turns and breathes with the current voice activity.
struct VoiceBubbleOrb: View {
    enum Mode: Equatable {
        case idle
        case listening
        case processing
        case speaking
    }

    var mode: Mode = .idle
    var level: CGFloat = 0
    var size: CGFloat = 164

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false
    @State private var orbiting = false
    @State private var bubbleSpinning = false

    private var orbitDuration: Double {
        switch mode {
        case .idle: return 22
        case .listening: return 9
        case .processing: return 5
        case .speaking: return 11
        }
    }

    private var breathDuration: Double {
        switch mode {
        case .idle: return 3.8
        case .listening: return 1.0
        case .processing: return 0.8
        case .speaking: return 1.3
        }
    }

    private var activity: CGFloat {
        max(min(level, 1), mode == .processing ? 0.24 : 0.035)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.cyan.opacity(0.20 + 0.18 * activity),
                                 Color.blue.opacity(0.10),
                                 Color.purple.opacity(0.12), .clear],
                        center: .center,
                        startRadius: size * 0.12,
                        endRadius: size * 0.92
                    )
                )
                .frame(width: size * 1.62, height: size * 1.62)
                .scaleEffect(breathing ? 1.08 : 0.94)
                .blur(radius: size * 0.10)

            // Rear orbital track: the perspective tilt gives the ring a glassy,
            // three-dimensional path without needing a heavy 3D scene.
            Ellipse()
                .strokeBorder(
                    AngularGradient(
                        colors: [Color.cyan.opacity(0.14), .white.opacity(0.82),
                                 Color.purple.opacity(0.84), Color.blue.opacity(0.22),
                                 Color.cyan.opacity(0.72), .white.opacity(0.14)],
                        center: .center
                    ),
                    lineWidth: max(1.0, size * 0.012)
                )
                .frame(width: size * 1.46, height: size * 0.62)
                .rotation3DEffect(.degrees(64), axis: (x: 1, y: 0, z: 0))
                .rotationEffect(.degrees(orbiting ? 360 : 0))
                .opacity(0.84)
                .blur(radius: 0.35)

            Ellipse()
                .stroke(
                    LinearGradient(colors: [.white.opacity(0.03), .white.opacity(0.34),
                                            Color.cyan.opacity(0.22), .white.opacity(0.04)],
                                   startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: max(0.7, size * 0.006), lineCap: .round)
                )
                .frame(width: size * 1.30, height: size * 0.82)
                .rotation3DEffect(.degrees(-58), axis: (x: 0.8, y: 0.1, z: 1))
                .rotationEffect(.degrees(orbiting ? -180 : 0))
                .opacity(0.48)

            Image("VoiceBubble")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .rotationEffect(.degrees(bubbleSpinning ? 360 : 0))
                .scaleEffect((breathing ? 1.025 : 0.985) + activity * 0.035)
                .shadow(color: .cyan.opacity(0.16 + 0.22 * activity),
                        radius: breathing ? size * 0.22 : size * 0.12)
                .shadow(color: .purple.opacity(0.12), radius: size * 0.11)

            // Small glass satellite moving along the outer orbit.
            Circle()
                .fill(
                    RadialGradient(colors: [.white, Color.cyan.opacity(0.88),
                                            Color.blue.opacity(0.46), .clear],
                                   center: .topLeading, startRadius: 0,
                                   endRadius: size * 0.075)
                )
                .frame(width: size * 0.105, height: size * 0.105)
                .overlay(Circle().strokeBorder(.white.opacity(0.72), lineWidth: 0.7))
                .shadow(color: .cyan.opacity(0.72), radius: size * 0.08)
                .offset(x: size * 0.70)
                .rotation3DEffect(.degrees(64), axis: (x: 1, y: 0, z: 0))
                .rotationEffect(.degrees(orbiting ? 360 : 0))
        }
        .frame(width: size * 1.56, height: size * 1.48)
        .contentTransition(.opacity)
        .onAppear(perform: startAnimations)
        .onChange(of: mode) { _, _ in startAnimations() }
        .onChange(of: reduceMotion) { _, _ in startAnimations() }
        .accessibilityHidden(true)
    }

    private func startAnimations() {
        breathing = false
        orbiting = false
        bubbleSpinning = false
        guard !reduceMotion else { return }

        withAnimation(.easeInOut(duration: breathDuration).repeatForever(autoreverses: true)) {
            breathing = true
        }
        withAnimation(.linear(duration: orbitDuration).repeatForever(autoreverses: false)) {
            orbiting = true
        }
        withAnimation(.linear(duration: 52).repeatForever(autoreverses: false)) {
            bubbleSpinning = true
        }
    }
}
