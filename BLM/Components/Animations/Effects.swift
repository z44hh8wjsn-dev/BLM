import SwiftUI

/// Monochrome light that travels around a rounded shape. It is driven by TimelineView, so it only
/// redraws while active, and it holds still when Reduce Motion is on.
struct FlowingGlow: View {
    var cornerRadius: CGFloat = 30
    var isActive: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let period = 2.6

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isActive || reduceMotion)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
            let angle = Angle.degrees(reduceMotion ? 0 : phase * 360)
            ZStack {
                sweep(angle).blur(radius: 9).opacity(0.85)
                sweep(angle).blur(radius: 2.5).opacity(0.95)
            }
        }
        .opacity(isActive ? 1 : 0)
        .animation(.easeInOut(duration: 0.35), value: isActive)
        .allowsHitTesting(false)
    }

    private func sweep(_ angle: Angle) -> some View {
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
            .rotationEffect(angle)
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

enum BLMTransitions {
    /// A restrained fade-through transition used when the main app section changes.
    static var screen: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.985)).combined(with: .move(edge: .bottom)),
            removal: .opacity.combined(with: .scale(scale: 0.992))
        )
    }

    /// Small glass-card transition for content that appears or disappears in place.
    static var glass: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.965)).combined(with: .move(edge: .bottom)),
            removal: .opacity.combined(with: .scale(scale: 0.985))
        )
    }
}

extension View {
    func shimmer() -> some View { modifier(Shimmer()) }

    /// A calm fade/scale/blur entrance for major sections and glass panels.
    /// The modifier respects the system Reduce Motion preference.
    func softAppear(delay: Double = 0, distance: CGFloat = 12, scale: CGFloat = 0.985) -> some View {
        modifier(SoftAppear(delay: delay, distance: distance, scale: scale))
    }

    /// Fades and slides a row in with a short delay per index. Used by the sidebar and setup screen.
    /// Under Reduce Motion the row simply appears.
    func staggered(index: Int, visible: Bool) -> some View {
        modifier(StaggeredReveal(index: index, visible: visible))
    }
}

private struct SoftAppear: ViewModifier {
    let delay: Double
    let distance: CGFloat
    let scale: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible || reduceMotion ? 1 : 0)
            .offset(y: reduceMotion || visible ? 0 : distance)
            .scaleEffect(reduceMotion || visible ? 1 : scale)
            .blur(radius: reduceMotion || visible ? 0 : 7)
            .onAppear {
                guard !reduceMotion else { visible = true; return }
                withAnimation(.spring(response: 0.58, dampingFraction: 0.88).delay(max(0, delay))) {
                    visible = true
                }
            }
            .onChange(of: reduceMotion) { _, enabled in
                if enabled { visible = true }
            }
    }
}

private struct StaggeredReveal: ViewModifier {
    let index: Int
    let visible: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(visible || reduceMotion ? 1 : 0)
            .offset(x: visible || reduceMotion ? 0 : -16)
            .scaleEffect(visible || reduceMotion ? 1 : 0.985)
            .blur(radius: visible || reduceMotion ? 0 : 5)
            .animation(
                reduceMotion ? nil :
                    .spring(response: 0.46, dampingFraction: 0.88).delay(visible ? Double(index) * 0.035 : 0),
                value: visible)
    }
}
