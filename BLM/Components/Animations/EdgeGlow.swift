import SwiftUI

/// A soft glow along the top or bottom edge of the screen, mixing white and black tones.
/// It drifts slowly, and it is still when Reduce Motion is on or when it is not active.
struct EdgeGlow: View {
    enum Edge { case top, bottom }

    var edge: Edge = .bottom
    var isActive: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: reduceMotion || !isActive)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { proxy in
                let w = proxy.size.width
                let h = proxy.size.height
                let y = edge == .bottom ? h - 26 : 26
                ZStack {
                    glowBlob(.white.opacity(0.34), width: w * 0.55, height: 90)
                        .position(x: w * (0.25 + 0.08 * sin(t * 0.35)), y: y)
                    glowBlob(Color(white: 0.6).opacity(0.30), width: w * 0.50, height: 80)
                        .position(x: w * (0.70 + 0.10 * sin(t * 0.27 + 1.3)), y: y)
                    glowBlob(Color(white: 0.04).opacity(0.85), width: w * 0.70, height: 70)
                        .position(x: w * (0.48 + 0.12 * sin(t * 0.21 + 2.1)), y: y)
                }
                .frame(width: w, height: h)
            }
            .mask(
                LinearGradient(colors: edge == .bottom ? [.clear, .black] : [.black, .clear],
                               startPoint: .top, endPoint: .bottom)
            )
        }
        .allowsHitTesting(false)
    }

    private func glowBlob(_ color: Color, width: CGFloat, height: CGFloat) -> some View {
        Ellipse()
            .fill(color)
            .frame(width: width, height: height)
            .blur(radius: 34)
    }
}
