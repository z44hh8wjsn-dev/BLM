import CoreGraphics
import SwiftUI
import XCTest

final class AutoScreenFitterTests: XCTestCase {
    func testLargeWindowIsNotScaled() {
        XCTAssertEqual(AutoScreenFitter<EmptyView>.scale(for: CGSize(width: 1180, height: 820)), 1)
        XCTAssertEqual(AutoScreenFitter<EmptyView>.scale(for: CGSize(width: 820, height: 1180)), 1)
    }

    func testNarrowWindowScalesDownToFit() {
        let scale = AutoScreenFitter<EmptyView>.scale(for: CGSize(width: 600, height: 600))
        XCTAssertEqual(scale, 600.0 / 760.0, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(760 * scale, 600 + 0.001)
    }

    func testScaleNeverGoesBelowMinimum() {
        XCTAssertEqual(AutoScreenFitter<EmptyView>.scale(for: CGSize(width: 320, height: 800)), 0.5)
    }

    func testZeroSizeFallsBackToFullScale() {
        XCTAssertEqual(AutoScreenFitter<EmptyView>.scale(for: .zero), 1)
    }
}
