/**
 * File: GestureMotionTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: A flick's projected end, a spring's starting speed, the rubber band past an edge,
 *              the pacing of haptics, and the Read Aloud player that uses them when it is dragged.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteUI

@MainActor
final class GestureMotionTests: XCTestCase {
    func testAFlickCoastsAsFarAsAScrollViewWouldAndAStillFingerNotAtAll() {
        // Apple's projection: velocity / 1000 × rate / (1 − rate); 1,000 points a second
        // at the normal rate coasts 499 points.
        XCTAssertEqual(GestureMotion.projectedDistance(velocity: 1000), 499, accuracy: 0.5)
        XCTAssertEqual(GestureMotion.projectedDistance(velocity: -1000), -499, accuracy: 0.5)
        XCTAssertEqual(GestureMotion.projectedDistance(velocity: 0), 0)
        XCTAssertEqual(GestureMotion.projectedDistance(velocity: 1000, decelerationRate: 1), 0, "a rate that never slows has no end")
        let end = GestureMotion.projectedPoint(from: CGPoint(x: 100, y: 100), velocity: CGVector(dx: 0, dy: 1000))
        XCTAssertEqual(end.x, 100)
        XCTAssertEqual(end.y, 599, accuracy: 0.5)
    }

    func testASpringStartsWithTheShareOfTheFingersSpeedTowardItsDestination() {
        let start = CGPoint(x: 0, y: 0)
        let end = CGPoint(x: 0, y: 200)
        // 400 points a second toward a place 200 points away: twice the distance a second.
        XCTAssertEqual(GestureMotion.relativeVelocity(velocity: CGVector(dx: 0, dy: 400), from: start, to: end), 2, accuracy: 0.001)
        // Moving away from it: the spring starts by going on a little, then turns back.
        XCTAssertEqual(GestureMotion.relativeVelocity(velocity: CGVector(dx: 0, dy: -400), from: start, to: end), -2, accuracy: 0.001)
        // Sideways speed does not count.
        XCTAssertEqual(GestureMotion.relativeVelocity(velocity: CGVector(dx: 400, dy: 0), from: start, to: end), 0, accuracy: 0.001)
        // Already there: no speed to carry.
        XCTAssertEqual(GestureMotion.relativeVelocity(velocity: CGVector(dx: 0, dy: 400), from: end, to: end), 0)
    }

    func testTheRubberBandGivesLessTheFurtherItIsPulledAndNeverReachesItsCeiling() {
        let ceiling = 100.0
        let small = GestureMotion.rubberBand(overshoot: 20, ceiling: ceiling)
        let large = GestureMotion.rubberBand(overshoot: 200, ceiling: ceiling)
        let huge = GestureMotion.rubberBand(overshoot: 100_000, ceiling: ceiling)
        XCTAssertGreaterThan(small, 0)
        XCTAssertLessThan(small, 20, "it follows less than the finger")
        XCTAssertGreaterThan(large, small)
        XCTAssertLessThan(large - small, 180, "each further point of pull gives less")
        XCTAssertLessThan(huge, ceiling, "however far it is pulled")
        XCTAssertGreaterThan(huge, 99)
        XCTAssertEqual(GestureMotion.rubberBand(overshoot: -20, ceiling: ceiling), -small, accuracy: 0.0001, "the same both ways")
        XCTAssertEqual(GestureMotion.rubberBand(overshoot: 0, ceiling: ceiling), 0)
        // Inside the bounds a position is left alone; past them it is banded from the edge.
        XCTAssertEqual(GestureMotion.rubberBanded(50, lower: 0, upper: 100, ceiling: ceiling), 50)
        XCTAssertEqual(GestureMotion.rubberBanded(120, lower: 0, upper: 100, ceiling: ceiling), 100 + small, accuracy: 0.0001)
        XCTAssertEqual(GestureMotion.rubberBanded(-20, lower: 0, upper: 100, ceiling: ceiling), -small, accuracy: 0.0001)
    }

    func testHapticsPlayAtMostTwentyFiveTimesASecond() {
        var pacing = HapticPacing()
        XCTAssertTrue(pacing.allowsHaptic(atSeconds: 10))
        XCTAssertFalse(pacing.allowsHaptic(atSeconds: 10.02), "20 ms after the last one")
        XCTAssertTrue(pacing.allowsHaptic(atSeconds: 10.05))
        XCTAssertFalse(pacing.allowsHaptic(atSeconds: 10.07))
        XCTAssertTrue(pacing.allowsHaptic(atSeconds: 10.5))
    }

    func testTheReadAloudPlayerFollowsTheFingerAndStretchesOnlyPastTheWindowsEdge() {
        let window = CGRect(x: 0, y: 0, width: 402, height: 874)
        let panel = ReadAloudPlayerPlacement.frame(for: .bottom, panelSize: CGSize(width: 362, height: 104), in: window)
        // Inside the window it follows one to one.
        let inside = ReadAloudPlayerPlacement.followedOffset(CGSize(width: 0, height: -300), panelFrame: panel, in: window)
        XCTAssertEqual(inside.height, -300, accuracy: 0.001)
        // Pulled 400 points past the bottom edge it stretches, but never past the ceiling.
        let roomBelow = window.maxY - panel.maxY
        let pulled = ReadAloudPlayerPlacement.followedOffset(CGSize(width: 0, height: roomBelow + 400), panelFrame: panel, in: window)
        XCTAssertGreaterThan(pulled.height, roomBelow)
        XCTAssertLessThan(pulled.height, roomBelow + ReadAloudPlayerPlacement.dragStretchCeiling)
        // Sideways the panel is almost as wide as the phone: it has 20 points each way.
        let sideways = ReadAloudPlayerPlacement.followedOffset(CGSize(width: 300, height: 0), panelFrame: panel, in: window)
        XCTAssertLessThan(sideways.width, 20 + ReadAloudPlayerPlacement.dragStretchCeiling)
    }

    func testAFlickedPlayerLandsWhereTheFlickWasGoingWithItsSpeed() {
        let window = CGRect(x: 0, y: 0, width: 402, height: 874)
        let panel = ReadAloudPlayerPlacement.frame(for: .bottom, panelSize: CGSize(width: 362, height: 104), in: window)
        // Let go a little way up, still in the bottom half, but flicked upward: it goes to the top.
        let flicked = ReadAloudPlayerPlacement.thrown(from: panel, offset: CGSize(width: 0, height: -150), in: window,
                                                      velocity: CGVector(dx: 0, dy: -1500))
        XCTAssertEqual(flicked.destination, .top)
        XCTAssertGreaterThan(flicked.relativeVelocity, 0, "the spring starts with the flick's speed toward the top")
        // Let go at the same place without speed: it settles back at the bottom, from rest.
        let dropped = ReadAloudPlayerPlacement.thrown(from: panel, offset: CGSize(width: 0, height: -150), in: window,
                                                      velocity: CGVector(dx: 0, dy: 0))
        XCTAssertEqual(dropped.destination, .bottom)
        XCTAssertEqual(dropped.relativeVelocity, 0)
    }

    func testEveryRoleIsASpringAndReduceMotionTurnsThemOff() {
        // Every role answers with an animation unless Reduce Motion is on; the springs differ.
        for role in [MotionRole.control, .surface, .thrown] {
            XCTAssertEqual(GraphiteMotion.animation(for: role) == nil, GraphiteMotion.isReduced)
        }
        XCTAssertNotEqual(GraphiteMotion.spring(for: .control), GraphiteMotion.spring(for: .surface))
        XCTAssertNotEqual(GraphiteMotion.spring(for: .surface), GraphiteMotion.spring(for: .thrown))
    }
}
