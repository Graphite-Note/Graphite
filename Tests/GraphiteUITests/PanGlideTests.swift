/**
 * File: PanGlideTests.swift
 * -------------------------
 * Layer: Tests
 * Description: A pan of the graph or the canvas: the rubber band past the edge of the content, the coast at the
 *              finger's speed, the spring back from past the edge, and where the content may be pushed to.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteUI

final class PanGlideTests: XCTestCase {
    private func run(_ glide: inout PanGlide, seconds: Double) {
        var elapsed = 0.0
        while elapsed < seconds, glide.isMoving {
            glide.advance(by: 1.0 / 60)
            elapsed += 1.0 / 60
        }
    }

    func testAPanInsideTheBoundsFollowsTheFingerExactly() {
        var glide = PanGlide(position: SIMD2(10, 20), lower: SIMD2(-100, -100), upper: SIMD2(100, 100))
        glide.drag(by: SIMD2(30, -40))
        XCTAssertEqual(glide.shown, SIMD2(40, -20))
        XCTAssertFalse(glide.isMoving)
    }

    func testPastTheEdgeTheBoardFollowsLessAndNeverMoreThanTheCeiling() {
        var glide = PanGlide(position: .zero, lower: SIMD2(-100, -100), upper: SIMD2(100, 100))
        glide.drag(by: SIMD2(160, 0))
        let shortPull = glide.shown.x - 100
        XCTAssertGreaterThan(shortPull, 0)
        XCTAssertLessThan(shortPull, 60, "it follows less than the finger's 60 points")
        glide.drag(by: SIMD2(100_000, 0))
        XCTAssertLessThan(glide.shown.x - 100, PanGlide.rubberBandCeiling)
        XCTAssertEqual(glide.shown.y, 0, "the other axis is untouched")
    }

    func testAFlickCoastsAsFarAsAScrollViewWouldAndThenStops() {
        var glide = PanGlide(position: .zero)
        glide.release(velocity: SIMD2(1000, 0))
        run(&glide, seconds: 6)
        XCTAssertFalse(glide.isMoving, "a coast stops by itself")
        // 1,000 points a second coasts about 499 points (GestureMotion.projectedDistance).
        XCTAssertEqual(glide.shown.x, GestureMotion.projectedDistance(velocity: 1000), accuracy: 12)
        XCTAssertEqual(glide.shown.y, 0)
    }

    func testAFlickToTheEdgeIsHeldByTheBandAndSpringsBackToTheEdge() {
        var glide = PanGlide(position: SIMD2(80, 0), lower: SIMD2(-100, -100), upper: SIMD2(100, 100))
        glide.release(velocity: SIMD2(2000, 0))
        var farthest = 0.0
        var elapsed = 0.0
        while glide.isMoving, elapsed < 5 {
            glide.advance(by: 1.0 / 60)
            elapsed += 1.0 / 60
            farthest = max(farthest, glide.shown.x)
        }
        XCTAssertGreaterThan(farthest, 100, "it went past the edge")
        XCTAssertLessThan(farthest, 100 + PanGlide.rubberBandCeiling, "the band held it")
        XCTAssertFalse(glide.isMoving)
        XCTAssertEqual(glide.shown.x, 100, accuracy: 0.01, "it came to rest at the edge")
        XCTAssertLessThan(elapsed, 2.5, "and quickly")
    }

    func testABoardLetGoPastTheEdgeSpringsBackWithoutSwinging() {
        var glide = PanGlide(position: .zero, lower: SIMD2(-100, -100), upper: SIMD2(100, 100))
        glide.drag(by: SIMD2(0, 180))
        glide.release(velocity: .zero)
        var previous = glide.shown.y
        var elapsed = 0.0
        while glide.isMoving, elapsed < 3 {
            glide.advance(by: 1.0 / 60)
            elapsed += 1.0 / 60
            XCTAssertLessThanOrEqual(glide.shown.y, previous + 0.0001, "it only comes back")
            previous = glide.shown.y
        }
        XCTAssertEqual(glide.shown.y, 100, accuracy: 0.01)
    }

    func testAFingerTakingHoldStopsTheCoastWhereTheBoardIs() {
        var glide = PanGlide(position: .zero)
        glide.release(velocity: SIMD2(1500, 0))
        glide.advance(by: 0.1)
        let heldAt = glide.position
        XCTAssertGreaterThan(heldAt.x, 0)
        glide.hold()
        XCTAssertFalse(glide.isMoving)
        XCTAssertEqual(glide.advance(by: 1), false)
        XCTAssertEqual(glide.position, heldAt)
    }

    func testReduceMotionGoesStraightToTheNearestPlaceToRest() {
        var glide = PanGlide(position: SIMD2(300, -250), lower: SIMD2(-100, -100), upper: SIMD2(100, 100))
        glide.release(velocity: SIMD2(900, 900))
        glide.settleAtOnce()
        XCTAssertFalse(glide.isMoving)
        XCTAssertEqual(glide.position, SIMD2(100, -100))
    }

    func testTheContentKeepsItsMarginInViewAtBothEnds() {
        // Content from 0 to 500 units at 1 point per unit in a 400-point view, 96 points kept.
        let range = PanGlide.range(contentLower: 0, contentUpper: 500, scale: 1, viewLength: 400)
        XCTAssertEqual(range.lowerBound, 96 - 500)
        XCTAssertEqual(range.upperBound, 400 - 96)
        // Zoomed in, the same content reaches further.
        let zoomed = PanGlide.range(contentLower: 0, contentUpper: 500, scale: 2, viewLength: 400)
        XCTAssertEqual(zoomed.lowerBound, 96 - 1000)
    }

    func testAViewTooShortForTheMarginCentersTheContent() {
        let range = PanGlide.range(contentLower: 0, contentUpper: 10, scale: 1, viewLength: 100)
        XCTAssertEqual(range.lowerBound, range.upperBound)
    }
}
