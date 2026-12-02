import SwiftUI

/// Siri-style white line that sweeps around a rounded shape: a bright head with a soft glow and a short trail.
/// It is deliberately monochrome, not a rainbow gradient.
struct FlowingGlow: View {
    var cornerRadius: CGFloat = 30
    var isActive: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = false

    var body: some View {
        ZStack {
            sweep.blur(radius: 9).opacity(0.85)
            sweep.blur(radius: 2.5).opacity(0.95)
        }
        .opacity(isActive ? 1 : 0)
        .animation(.easeInOut(duration: 0.35), value: isActive)
        .onAppear(perform: start)
        .allowsHitTesting(false)
    }

    private var sweep: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                AngularGradient(
                    gradient: Gradient(stops: [
                        .init(color: .clear, location: 0.00),
                        .init(color: .white.opacity(0.22), location: 0.10),
                        .init(color: .white, location: 0.16),
                        .init(color: .white.opacity(0.22), location: 0.22),
                        .init(color: .clear, location: 0.32),
                        .init(color: .clear, location: 1.00)
                    ]),
                    center: .center),
                lineWidth: 2)
            .rotationEffect(.degrees(spin ? 360 : 0))
    }

    private func start() {
        guard !reduceMotion else { return }
        withAnimation(.linear(duration: 2.6).repeatForever(autoreverses: false)) { spin = true }
    }
}

/// Dot field that fades upward, drawn once per size change.
struct HalftoneDots: View {
    var color: Color = .white

    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 14
            let columns = Int(size.width / spacing) + 1
            let rows = Int(size.height / spacing) + 1
            for row in 0..<rows {
                for column in 0..<columns {
                    let x = CGFloat(column) * spacing
                    let y = CGFloat(row) * spacing
                    let dx = (x - size.width / 2) / size.width
                    let dy = (y - size.height) / size.height
                    let distance = sqrt(dx * dx * 2.2 + dy * dy * 2)
                    let strength = max(0, 1 - distance * 1.6)
                    guard strength > 0.03 else { continue }
                    let radius = 0.6 + strength * 1.4
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                        with: .color(color.opacity(strength * 0.8)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Skeleton shimmer: a light band that slides across the content.
struct Shimmer: ViewModifier {
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content.overlay(
            GeometryReader { proxy in
                LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: proxy.size.width * 0.6)
                    .offset(x: phase * proxy.size.width)
            }
            .mask(content)
        )
        .onAppear {
            withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1.2 }
        }
    }
}

extension View {
    func shimmer() -> some View { modifier(Shimmer()) }

    /// Fades and slides a row in with a short delay per index. Used by the sidebar when it opens.
    func staggered(index: Int, visible: Bool) -> some View {
        self
            .opacity(visible ? 1 : 0)
            .offset(x: visible ? 0 : -18)
            .animation(
                .spring(response: 0.42, dampingFraction: 0.86).delay(visible ? Double(index) * 0.035 : 0),
                value: visible)
    }
}
