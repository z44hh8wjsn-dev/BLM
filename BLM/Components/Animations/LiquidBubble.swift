import SwiftUI

/// A glossy liquid bubble for the voice screen. It deforms with live microphone level and
/// eases between idle, listening, processing and speaking. It is drawn with Canvas inside a
/// TimelineView, so no work is done while the view is off screen.
struct LiquidBubble: View {
    enum Mode: Equatable {
        case idle
        case listening
        case processing
        case speaking
    }

    var state: Mode = .idle
    /// Normalized microphone level in the range 0...1, taken from SpeechService.inputLevel.
    var level: CGFloat = 0
    var size: CGFloat = 150

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dynamics = BubbleDynamics()

    init(state: Mode = .idle, level: CGFloat = 0, size: CGFloat = 150) {
        self.state = state
        self.level = level
        self.size = size
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: reduceMotion)) { timeline in
            let frame = dynamics.advance(
                to: timeline.date.timeIntervalSinceReferenceDate,
                state: state,
                level: reduceMotion ? 0 : level)
            Canvas { context, canvasSize in
                LiquidBubbleRenderer.draw(frame, in: &context, size: canvasSize)
            }
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .accessibilityHidden(true)
    }

    private var frameInterval: Double {
        state == .idle ? 1.0 / 20.0 : 1.0 / 30.0
    }
}

/// The values the renderer needs for one frame.
struct BubbleFrame {
    var phase: Double
    var wobble: Double
    var amplitude: Double
    var glow: Double
}

/// Smooths the bubble's motion so state changes and microphone changes ease in and out.
/// Time and level are passed in by the caller, so this class holds no timers or observers.
final class BubbleDynamics {
    private var lastTime: Double?
    private var phase: Double = 0
    private var wobble: Double = 0
    private var amplitude: Double = 0.035
    private var speed: Double = 0.35
    private var glow: Double = 0.42
    private var smoothedLevel: Double = 0

    func advance(to time: Double, state: LiquidBubble.Mode, level: CGFloat) -> BubbleFrame {
        let dt = min(0.1, max(0, time - (lastTime ?? time)))
        lastTime = time

        // Fast attack and slower release keep the bubble responsive to speech without jitter.
        let input = Double(min(1, max(0, level)))
        let levelRate = input > smoothedLevel ? 30.0 : 6.0
        smoothedLevel += (input - smoothedLevel) * (1 - exp(-dt * levelRate))

        let target = BubbleDynamics.target(for: state, level: smoothedLevel, time: time)
        let easeAmplitude = 1 - exp(-dt * 12)
        let easeMotion = 1 - exp(-dt * 4)
        amplitude += (target.amplitude - amplitude) * easeAmplitude
        speed += (target.speed - speed) * easeMotion
        glow += (target.glow - glow) * easeMotion

        phase += dt * speed
        wobble += dt * (0.5 + speed * 0.6)

        return BubbleFrame(phase: phase, wobble: wobble, amplitude: amplitude, glow: glow)
    }

    private static func target(for state: LiquidBubble.Mode, level: Double, time: Double)
        -> (amplitude: Double, speed: Double, glow: Double) {
        switch state {
        case .idle:
            return (0.035, 0.35, 0.42)
        case .listening:
            let amplitude = min(0.22, 0.05 + 0.17 * level)
            return (amplitude, 0.7 + 0.8 * level, 0.7 + 0.3 * level)
        case .processing:
            return (0.05, 1.7, 0.85)
        case .speaking:
            let pulse = 0.5 + 0.5 * sin(time * 3.1)
            return (0.07 + 0.02 * pulse, 1.1, 0.95)
        }
    }
}

/// Draws the bubble: halo, dark glass body, flowing spectral light, specular highlights and rim.
enum LiquidBubbleRenderer {
    static func draw(_ frame: BubbleFrame, in context: inout GraphicsContext, size: CGSize) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let a = min(size.width, size.height) * 0.36
        let b = a * 0.8
        let blob = blobPath(centre: centre, a: a, b: b, frame: frame)

        drawHalo(centre: centre, a: a, glow: frame.glow, in: &context)
        drawBody(blob: blob, centre: centre, a: a, b: b, in: &context)
        drawRibbons(blob: blob, centre: centre, a: a, b: b, frame: frame, in: &context)
        drawSpecular(blob: blob, centre: centre, a: a, b: b, in: &context)
        drawRim(blob: blob, centre: centre, b: b, glow: frame.glow, in: &context)
    }

    // MARK: Shape

    /// Superellipse with a soft squircle exponent, deformed by three harmonics so the outline keeps moving.
    private static func squircle(_ value: Double) -> Double {
        let exponent = 2.0 / 2.8
        return (value < 0 ? -1 : 1) * pow(abs(value), exponent)
    }

    private static func blobPath(centre: CGPoint, a: CGFloat, b: CGFloat, frame: BubbleFrame) -> Path {
        let count = 128
        let amp = frame.amplitude
        let w = frame.wobble
        var path = Path()
        for index in 0..<count {
            let theta = Double(index) / Double(count) * 2 * Double.pi
            let first = 0.55 * sin(2 * theta + w)
            let second = 0.30 * sin(3 * theta - 0.7 * w + 1.1)
            let third = 0.15 * sin(5 * theta + 1.3 * w + 2.0)
            let deform = 1 + amp * (first + second + third)
            let x = centre.x + a * CGFloat(deform * squircle(cos(theta)))
            let y = centre.y + b * CGFloat(deform * squircle(sin(theta)))
            let point = CGPoint(x: x, y: y)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }

    // MARK: Layers

    private static func drawHalo(centre: CGPoint, a: CGFloat, glow: Double, in context: inout GraphicsContext) {
        let rect = CGRect(x: centre.x - a * 1.7, y: centre.y - a * 1.5, width: a * 3.4, height: a * 3.0)
        let shading = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [Color.white.opacity(0.10 * glow), Color.white.opacity(0)]),
            center: centre,
            startRadius: a * 0.6,
            endRadius: a * 1.7)
        context.fill(Path(ellipseIn: rect), with: shading)
    }

    private static func drawBody(blob: Path, centre: CGPoint, a: CGFloat, b: CGFloat,
                                 in context: inout GraphicsContext) {
        let body = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04), Color.black.opacity(0.88)]),
            center: CGPoint(x: centre.x, y: centre.y - b * 0.25),
            startRadius: 0,
            endRadius: a * 1.1)
        context.fill(blob, with: body)

        // Soft inner light along the edge gives the glass its thickness.
        var clipped = context
        clipped.clip(to: blob)
        clipped.drawLayer { layer in
            layer.addFilter(.blur(radius: 6))
            layer.stroke(blob, with: .color(.white.opacity(0.35)), lineWidth: 10)
        }
    }

    private static func drawRibbons(blob: Path, centre: CGPoint, a: CGFloat, b: CGFloat,
                                    frame: BubbleFrame, in context: inout GraphicsContext) {
        let palettes: [[Color]] = [
            [.red, .orange, .yellow, .white, .cyan, .blue],
            [.cyan, .blue, .purple, .white, .orange],
            [.yellow, .white, .pink, .cyan]
        ]
        var clipped = context
        clipped.clip(to: blob)
        clipped.blendMode = .plusLighter

        // Soft, blurred light body of each ribbon.
        clipped.drawLayer { layer in
            layer.addFilter(.blur(radius: 9))
            layer.opacity = 0.9 * frame.glow
            for index in palettes.indices {
                let path = ribbonPath(index: index, centre: centre, a: a, b: b, frame: frame, thickness: 1.0)
                let shading = ribbonShading(palettes[index], index: index, centre: centre, a: a, frame: frame)
                layer.fill(path, with: shading)
            }
        }

        // Thin, sharper core that gives the ribbon its bright edge.
        clipped.drawLayer { layer in
            layer.addFilter(.blur(radius: 2))
            layer.opacity = 0.7 * frame.glow
            for index in palettes.indices {
                let path = ribbonPath(index: index, centre: centre, a: a, b: b, frame: frame, thickness: 0.4)
                let shading = ribbonShading(palettes[index], index: index, centre: centre, a: a, frame: frame)
                layer.fill(path, with: shading)
            }
        }
    }

    /// A tapered band whose centre line bends with the phase, so the light appears to flow.
    private static func ribbonPath(index: Int, centre: CGPoint, a: CGFloat, b: CGFloat,
                                   frame: BubbleFrame, thickness: Double) -> Path {
        let steps = 48
        let i = Double(index)
        let lift = (i - 1) * 0.10
        var top: [CGPoint] = []
        var bottom: [CGPoint] = []
        for step in 0...steps {
            let u = Double(step) / Double(steps) * 2 - 1
            let envelope = pow(max(0, 1 - u * u), 0.8)
            let bend = sin(u * Double.pi * 1.1 + frame.phase * 0.9 + i * 1.4) * 0.16
            let swell = 0.13 + 0.06 * cos(u * 2.1 + frame.phase * 0.7 + i)
            let x = centre.x + CGFloat(u) * a * 1.05
            let centreY = centre.y + b * CGFloat(lift + bend * envelope)
            let half = b * CGFloat(swell * envelope * thickness)
            top.append(CGPoint(x: x, y: centreY - half))
            bottom.append(CGPoint(x: x, y: centreY + half))
        }
        var path = Path()
        guard let first = top.first else { return path }
        path.move(to: first)
        for point in top.dropFirst() {
            path.addLine(to: point)
        }
        for point in bottom.reversed() {
            path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }

    private static func ribbonShading(_ colors: [Color], index: Int, centre: CGPoint, a: CGFloat,
                                      frame: BubbleFrame) -> GraphicsContext.Shading {
        let shift = a * 0.7 * CGFloat(sin(frame.phase * 0.6 + Double(index) * 1.7))
        return .linearGradient(
            Gradient(colors: colors),
            startPoint: CGPoint(x: centre.x - a + shift, y: centre.y),
            endPoint: CGPoint(x: centre.x + a + shift, y: centre.y))
    }

    private static func drawSpecular(blob: Path, centre: CGPoint, a: CGFloat, b: CGFloat,
                                     in context: inout GraphicsContext) {
        var clipped = context
        clipped.clip(to: blob)
        clipped.drawLayer { layer in
            layer.addFilter(.blur(radius: 8))
            let top = CGRect(x: centre.x - a * 0.55, y: centre.y - b * 0.78, width: a * 0.9, height: b * 0.38)
            layer.fill(Path(ellipseIn: top), with: .color(.white.opacity(0.28)))
        }
        clipped.drawLayer { layer in
            layer.addFilter(.blur(radius: 14))
            let bottom = CGRect(x: centre.x - a * 0.5, y: centre.y + b * 0.62, width: a * 1.0, height: b * 0.5)
            layer.fill(Path(ellipseIn: bottom), with: .color(.white.opacity(0.10)))
        }
    }

    private static func drawRim(blob: Path, centre: CGPoint, b: CGFloat, glow: Double,
                                in context: inout GraphicsContext) {
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 5))
            layer.stroke(blob, with: .color(.white.opacity(0.22 + 0.2 * glow)), lineWidth: 4)
        }
        let rim = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0.08), Color.white.opacity(0.35)]),
            startPoint: CGPoint(x: centre.x, y: centre.y - b),
            endPoint: CGPoint(x: centre.x, y: centre.y + b))
        context.stroke(blob, with: rim, lineWidth: 1.2)
    }
}
