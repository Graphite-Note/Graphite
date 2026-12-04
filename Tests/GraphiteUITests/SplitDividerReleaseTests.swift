/**
 * File: SplitDividerReleaseTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Where the divider between the two sides lands when the finger lets go on the iPad: the nearest of a
 *              third, a half and two thirds of where the finger was taking it, a closed side only after a pull past
 *              the range, and the rubber band past the range's ends while dragging.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class SplitDividerReleaseTests: XCTestCase {
    private let range = TabLayout.splitFractionRange
    private let length = 1_000.0

    private func release(at fraction: Double, velocity: Double) -> SplitDividerRelease {
        SplitDividerRelease.decide(releasedAt: fraction, velocityPointsPerSecond: velocity, availableLength: length, allowedRange: range)
    }

    func testTheRestingPlacesAreAThirdAHalfAndTwoThirdsAllInsideTheRange() {
        XCTAssertEqual(SplitDividerRelease.restingFractions, [1.0 / 3, 0.5, 2.0 / 3])
        for restingFraction in SplitDividerRelease.restingFractions { XCTAssertTrue(range.contains(restingFraction)) }
    }

    func testAFingerLettingGoStillLandsOnTheNearestRestingPlace() {
        XCTAssertEqual(release(at: 0.42, velocity: 0), .settle(fraction: 0.5))
        XCTAssertEqual(release(at: 0.38, velocity: 0), .settle(fraction: 1.0 / 3))
        XCTAssertEqual(release(at: 0.70, velocity: 0), .settle(fraction: 2.0 / 3))
    }

    func testAFlickLandsWhereItWasGoingNotWhereTheFingerStopped() {
        // Let go at 0.45, near the half, moving 400 points a second toward the second side: it coasts about 200 points.
        let projected = SplitDividerRelease.projectedFraction(releasedAt: 0.45, velocityPointsPerSecond: 400, availableLength: length)
        XCTAssertEqual(projected, 0.45 + GestureMotion.projectedDistance(velocity: 400) / length, accuracy: 0.000_1)
        XCTAssertGreaterThan(projected, 0.6)
        XCTAssertEqual(release(at: 0.45, velocity: 400), .settle(fraction: 2.0 / 3))
        XCTAssertEqual(release(at: 0.55, velocity: -400), .settle(fraction: 1.0 / 3))
    }

    func testAFastFlickFromTheMiddleLandsOnAThirdAndClosesNothing() {
        XCTAssertEqual(release(at: 0.5, velocity: -5_000), .settle(fraction: 1.0 / 3))
        XCTAssertEqual(release(at: 0.5, velocity: 5_000), .settle(fraction: 2.0 / 3))
    }

    func testPulledPastTheRangeAndFlickedOnTheSideThereCloses() {
        XCTAssertEqual(release(at: 0.22, velocity: -1_000), .close(.first))
        XCTAssertEqual(release(at: 0.78, velocity: 1_000), .close(.second))
    }

    func testPulledPastTheRangeAndLetGoStillItLandsOnTheNearestThird() {
        XCTAssertEqual(release(at: 0.22, velocity: 0), .settle(fraction: 1.0 / 3))
        XCTAssertEqual(release(at: 0.78, velocity: 0), .settle(fraction: 2.0 / 3))
        XCTAssertEqual(release(at: 0.22, velocity: 300), .settle(fraction: 1.0 / 3), "Flicked back toward the middle, it stays open.")
    }

    func testARangeWithoutAThirdKeepsTheDividerInsideIt() {
        XCTAssertEqual(SplitDividerRelease.nearestRestingFraction(to: 0.1, allowedRange: 0.4...0.45), 0.4)
        XCTAssertEqual(SplitDividerRelease.nearestRestingFraction(to: 0.9, allowedRange: 0.4...0.6), 0.5)
    }

    func testTheLandingSpringStartsAtTheFingersSpeed() {
        // 200 points to travel at 400 points a second: two travels a second.
        XCTAssertEqual(SplitDividerRelease.springVelocity(from: 0.3, to: 0.5, velocityPointsPerSecond: 400, availableLength: length), 2, accuracy: 0.000_1)
        XCTAssertEqual(SplitDividerRelease.springVelocity(from: 0.5, to: 0.5, velocityPointsPerSecond: 400, availableLength: length), 0)
    }

    func testOnTheIPadTheDragFollowsTheFingerALittlePastTheRangeAndOnTheMacItStops() {
        var stopping = SplitDividerDrag()
        XCTAssertEqual(stopping.change(translation: -400, availableLength: CGFloat(length), layoutFraction: 0.5, overshoot: .stopsAtRange), range.lowerBound)
        var banding = SplitDividerDrag()
        let banded = banding.change(translation: -400, availableLength: CGFloat(length), layoutFraction: 0.5, overshoot: .rubberBands)
        XCTAssertLessThan(banded, range.lowerBound, "The divider follows past the range.")
        XCTAssertGreaterThan(banded, range.lowerBound - SplitDividerRelease.overshootCeilingPoints / length, "Never more than the band's ceiling.")
        XCTAssertEqual(banding.change(translation: -50, availableLength: CGFloat(length), layoutFraction: 0.5, overshoot: .rubberBands), 0.45,
                       accuracy: 0.000_1, "Inside the range it follows the finger exactly.")
        #if os(macOS)
        XCTAssertEqual(SplitDividerDrag.Overshoot.current, .stopsAtRange)
        #else
        XCTAssertEqual(SplitDividerDrag.Overshoot.current, .rubberBands)
        #endif
    }
}
