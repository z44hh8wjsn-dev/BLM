import CoreGraphics
import SwiftUI
import XCTest

final class AutoScreenFitterTests: XCTestCase {
    func testPortraitSceneUsesAvailableBoundsWithoutScaling() {
        XCTAssertEqual(
            AutoScreenFitter<EmptyView>.sceneSize(for: CGSize(width: 512, height: 736)),
            CGSize(width: 512, height: 736)
        )
    }

    func testLandscapeSceneUsesAvailableBoundsWithoutScaling() {
        XCTAssertEqual(
            AutoScreenFitter<EmptyView>.sceneSize(for: CGSize(width: 1180, height: 820)),
            CGSize(width: 1180, height: 820)
        )
    }

    func testTransientZeroBoundsAreClampedToSafeDimensions() {
        XCTAssertEqual(
            AutoScreenFitter<EmptyView>.sceneSize(for: .zero),
            CGSize(width: 1, height: 1)
        )
    }
}
