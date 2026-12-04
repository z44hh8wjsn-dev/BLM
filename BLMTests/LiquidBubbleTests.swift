import XCTest
@testable import BLM

final class LiquidBubbleTests: XCTestCase {
    func testAmplitudeStaysWithinCapWhileLoud() {
        let dynamics = BubbleDynamics()
        var time = 0.0
        var last: BubbleFrame?
        for _ in 0..<600 {
            time += 1.0 / 30.0
            last = dynamics.advance(to: time, state: .listening, level: 1)
        }
        XCTAssertLessThanOrEqual(last?.amplitude ?? 1, 0.24)
    }

    func testReturnsToIdleAfterMicrophoneStops() {
        let dynamics = BubbleDynamics()
        var time = 0.0
        for _ in 0..<60 {
            time += 1.0 / 30.0
            _ = dynamics.advance(to: time, state: .listening, level: 1)
        }
        var last: BubbleFrame?
        for _ in 0..<300 {
            time += 1.0 / 30.0
            last = dynamics.advance(to: time, state: .idle, level: 0)
        }
        XCTAssertLessThan(last?.amplitude ?? 1, 0.04)
    }
}
