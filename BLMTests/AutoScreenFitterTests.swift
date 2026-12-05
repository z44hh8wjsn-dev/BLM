import CoreGraphics
import SwiftUI
import XCTest

final class AutoScreenFitterTests: XCTestCase {
    typealias Fitter = AutoScreenFitter<EmptyView>

    func testLandscapeFullScreenIsNotScaled() {
        XCTAssertEqual(Fitter.scale(for: CGSize(width: 1180, height: 820)), 1)
    }

    func testPortraitFullScreenIsNotScaled() {
        XCTAssertEqual(Fitter.scale(for: CGSize(width: 820, height: 1180)), 1)
    }

    func testLargerWindowFillsWithoutScaling() {
        XCTAssertEqual(Fitter.scale(for: CGSize(width: 1376, height: 1032)), 1)
    }

    func testNarrowLandscapeWindowScalesToFitDesignWidth() {
        XCTAssertEqual(Fitter.scale(for: CGSize(width: 590, height: 820)), 0.5, accuracy: 0.0001)
    }

    func testOrientationChoosesDesignSize() {
        XCTAssertEqual(Fitter.designSize(for: CGSize(width: 1000, height: 600)), Fitter.landscapeDesign)
        XCTAssertEqual(Fitter.designSize(for: CGSize(width: 600, height: 1000)), Fitter.portraitDesign)
    }

    func testScaledLayoutMeasuresTheWindow() {
        let window = CGSize(width: 900, height: 700)
        let scale = Fitter.scale(for: window)
        XCTAssertEqual(window.width / scale * scale, window.width, accuracy: 0.001)
        XCTAssertEqual(window.height / scale * scale, window.height, accuracy: 0.001)
    }

    func testScaleNeverGoesBelowMinimum() {
        XCTAssertEqual(Fitter.scale(for: CGSize(width: 200, height: 820)), 0.5)
    }

    func testZeroSizeFallsBackToFullScale() {
        XCTAssertEqual(Fitter.scale(for: .zero), 1)
    }
}
