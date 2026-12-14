/**
 * File: QuickFontSizePinchPreviewTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The quick font size pinch draws the note larger or smaller about the fingers while it is under way and
 *              sets the size once, at the lift (#411).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import CoreGraphics
@testable import GraphiteUI

final class QuickFontSizePinchPreviewTests: XCTestCase {
    /// The preview steps with the size the pinch would set, measured from where it began.
    func testThePreviewIsTheSizeThePinchWouldSetOverTheSizeItBeganAt() throws {
        var progress = QuickFontSizePinchProgress()
        XCTAssertNil(progress.previewScale(forScale: 1.5), "A pinch that did not begin here draws nothing larger.")
        progress.begin(at: 16)
        XCTAssertEqual(try XCTUnwrap(progress.previewScale(forScale: 1.25)), 20.0 / 16.0, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(progress.previewScale(forScale: 1)), 1, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(progress.previewScale(forScale: 10)), CGFloat(NoteFontSize.adjustableRange.upperBound) / 16, accuracy: 0.0001,
                       "Never past the largest size, which the lift would set.")
        progress.end()
        XCTAssertNil(progress.previewScale(forScale: 1.25))
    }

    /// The point under the fingers stays where it is while the rest grows or shrinks about it.
    func testThePreviewKeepsThePointUnderTheFingersInPlace() {
        let middle = CGPoint(x: 400, y: 1_500)
        for focalPoint in [CGPoint(x: 120, y: 1_300), CGPoint(x: 700, y: 2_100), middle] {
            for previewScale in [CGFloat(0.75), 1.5] {
                let transform = QuickFontSizePinchProgress.previewTransform(previewScale: previewScale, focalPoint: focalPoint, viewMiddle: middle)
                // A view's transform acts about its middle: a point is moved from there.
                let fromMiddle = CGPoint(x: focalPoint.x - middle.x, y: focalPoint.y - middle.y).applying(transform)
                XCTAssertEqual(fromMiddle.x + middle.x, focalPoint.x, accuracy: 0.001)
                XCTAssertEqual(fromMiddle.y + middle.y, focalPoint.y, accuracy: 0.001)
                XCTAssertEqual(transform.a, previewScale, accuracy: 0.0001)
                XCTAssertEqual(transform.d, previewScale, accuracy: 0.0001)
            }
        }
    }
}
