import SwiftUI

/// Three dots that rise and fall in a wave, in the style of the Gemini loading mark. Monochrome.
/// The wave stops and the dots hold still when Reduce Motion is on.
struct WaveDots: View {
    var color: Color = .white
    var size: CGFloat = 5
    var period: Double = 1.1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: size * 0.9) {
                ForEach(0..<3, id: \.self) { index in
                    let raw = time / period - Double(index) * 0.18
                    let phase = raw - floor(raw)
                    let wave = (sin(phase * 2 * Double.pi) + 1) / 2
                    Circle()
                        .fill(color)
                        .frame(width: size, height: size)
                        .offset(y: -CGFloat(wave) * size * 0.9)
                        .opacity(0.35 + 0.65 * wave)
                }
            }
        }
        .frame(height: size * 2.4)
    }
}
