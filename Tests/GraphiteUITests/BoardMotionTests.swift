/**
 * File: BoardMotionTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The motion of the canvas board and the graph: the give of a pinch past the zoom limits, the spring a zoom
 *              command travels on, a Mac trackpad's scroll past the content, and the pointer's shape over the board.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
import CoreGraphics
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

final class ZoomRubberBandTests: XCTestCase {
    private let limits = 0.5...4.0

    func testWithinTheLimitsThePinchIsFollowedExactly() {
        for scale in [0.5, 1.3, 4.0] { XCTAssertEqual(ZoomRubberBand.shown(scale, limits: limits), scale) }
    }

    func testPastALimitTheScaleGivesLessThanTheFingersAndNeverRunsAway() {
        let past = ZoomRubberBand.shown(6, limits: limits)
        XCTAssertGreaterThan(past, 4)
        XCTAssertLessThan(past, 6)
        XCTAssertLessThan(ZoomRubberBand.shown(1_000_000, limits: limits), 4 * exp(ZoomRubberBand.ceiling))
        let under = ZoomRubberBand.shown(0.2, limits: limits)
        XCTAssertLessThan(under, 0.5)
        XCTAssertGreaterThan(under, 0.2)
    }

    func testACaughtStretchGoesOnFromWhereItIs() {
        for scale in [0.1, 6.0] {
            let shown = ZoomRubberBand.shown(scale, limits: limits)
            XCTAssertEqual(ZoomRubberBand.asked(forShown: shown, limits: limits), scale, accuracy: 0.0001)
            XCTAssertEqual(PinchZoom(shownScale: shown, limits: limits).shownScale, shown, accuracy: 0.0001)
        }
    }

    func testAPinchByStepsAndByMagnificationAgree() {
        var bySteps = PinchZoom(shownScale: 1, limits: limits)
        bySteps.magnify(by: 3)
        bySteps.magnify(by: 2)
        var byMagnification = PinchZoom(shownScale: 1, limits: limits)
        byMagnification.magnify(to: 6)
        XCTAssertEqual(bySteps.shownScale, byMagnification.shownScale, accuracy: 0.000001)
    }
}

final class CameraSpringTests: XCTestCase {
    private func run(_ spring: inout CameraSpring) {
        for _ in 0..<600 {
            if !spring.advance(by: 1.0 / 60) { break }
        }
    }

    func testTheCameraArrivesAtItsTargetWithoutPassingIt() {
        var spring = CameraSpring(scale: 1, point: .zero, anchor: .zero)
        spring.aim(scale: 2, point: SIMD2(100, -50), settleSeconds: 0.35)
        var highest = 1.0
        for _ in 0..<600 {
            let isMoving = spring.advance(by: 1.0 / 60)
            highest = max(highest, spring.scale)
            if !isMoving { break }
        }
        XCTAssertEqual(spring.scale, 2, accuracy: 0.000001)
        XCTAssertEqual(spring.point, SIMD2(100, -50))
        XCTAssertLessThanOrEqual(highest, 2.000001)
    }

    func testACameraAimedElsewhereOnTheWayKeepsItsSpeed() {
        var spring = CameraSpring(scale: 1, point: .zero, anchor: .zero)
        spring.aim(scale: 2, point: .zero, settleSeconds: 0.35)
        spring.advance(by: 0.05)
        let velocity = spring.velocity
        XCTAssertGreaterThan(velocity.x, 0)
        spring.aim(scale: 4, point: .zero, settleSeconds: 0.35)
        XCTAssertEqual(spring.velocity, velocity)
        run(&spring)
        XCTAssertEqual(spring.scale, 4, accuracy: 0.000001)
    }

    func testAnotherAnchorTellsTheSameCameraSoTheGraphViewIsUnchanged() {
        let size = CGSize(width: 400, height: 300)
        let viewport = GraphViewport(scale: 1.5, offset: SIMD2(20, -30))
        var spring = CameraSpring(viewport: viewport, anchor: CGPoint(x: 200, y: 150), in: size)
        spring.move(anchorTo: CGPoint(x: 50, y: 60))
        let told = spring.graphViewport(in: size)
        XCTAssertEqual(told.scale, 1.5, accuracy: 0.000001)
        XCTAssertEqual(told.offset.x, 20, accuracy: 0.000001)
        XCTAssertEqual(told.offset.y, -30, accuracy: 0.000001)
    }

    func testASpringBackAroundAPinchKeepsThePointUnderIt() {
        let size = CGSize(width: 400, height: 300), fingers = CGPoint(x: 90, y: 70)
        var stretched = GraphViewport()
        stretched.stretch(to: GraphViewport.maximumScale * 1.2, keepingInPlace: fingers, in: size)
        var limited = stretched
        limited.zoom(to: stretched.scale, keepingInPlace: fingers, in: size)
        var spring = CameraSpring(viewport: stretched, anchor: fingers, in: size)
        spring.aim(at: limited, in: size, settleSeconds: 0.45)
        let held = stretched.graphPosition(fingers, in: size)
        spring.advance(by: 0.08)
        let midway = spring.graphViewport(in: size)
        XCTAssertEqual(midway.graphPosition(fingers, in: size).x, held.x, accuracy: 0.000001)
        XCTAssertEqual(midway.graphPosition(fingers, in: size).y, held.y, accuracy: 0.000001)
        run(&spring)
        XCTAssertEqual(spring.scale, GraphViewport.maximumScale, accuracy: 0.000001)
    }
}

final class TrackpadPanTests: XCTestCase {
    private func glide() -> PanGlide { PanGlide(position: .zero, lower: SIMD2(-100, -100), upper: SIMD2(100, 100)) }

    private func run(_ glide: inout PanGlide) {
        for _ in 0..<600 where glide.isMoving { glide.advance(by: 1.0 / 60) }
    }

    func testFingersPastTheEdgeAreResistedAndTheBoardComesBackWhenTheyLift() {
        var pan = glide()
        pan.trackpad(.began, by: SIMD2(300, 0), seconds: 0, isReduceMotionOn: false)
        XCTAssertGreaterThan(pan.shown.x, 100)
        XCTAssertLessThanOrEqual(pan.shown.x, 100 + PanGlide.rubberBandCeiling)
        pan.trackpad(.lifted, by: .zero, seconds: 0, isReduceMotionOn: false)
        XCTAssertTrue(pan.isMoving)
        pan.trackpad(.coasting, by: SIMD2(40, 0), seconds: 1.0 / 60, isReduceMotionOn: false)
        XCTAssertEqual(pan.position.x, 300, "momentum adds nothing to a board springing back")
        run(&pan)
        XCTAssertEqual(pan.shown.x, 100, accuracy: 0.5)
    }

    func testMomentumCarriedPastTheEdgeSpringsBack() {
        var pan = glide()
        pan.trackpad(.began, by: SIMD2(80, 0), seconds: 0, isReduceMotionOn: false)
        pan.trackpad(.lifted, by: .zero, seconds: 0, isReduceMotionOn: false)
        XCTAssertFalse(pan.isMoving)
        pan.trackpad(.coasting, by: SIMD2(40, 0), seconds: 1.0 / 60, isReduceMotionOn: false)
        XCTAssertTrue(pan.isMoving)
        run(&pan)
        XCTAssertEqual(pan.shown.x, 100, accuracy: 0.5)
    }

    func testUnderReduceMotionTheBoardIsBackAtOnce() {
        var pan = glide()
        pan.trackpad(.began, by: SIMD2(300, 0), seconds: 0, isReduceMotionOn: true)
        pan.trackpad(.lifted, by: .zero, seconds: 0, isReduceMotionOn: true)
        XCTAssertFalse(pan.isMoving)
        XCTAssertEqual(pan.shown.x, 100)
    }

    func testABoardAlreadyFarPastItsContentDoesNotJump() {
        let far = PanGlide(position: SIMD2(500, 0), lower: SIMD2(-100, -100), upper: SIMD2(100, 100)).holdingItsPlace
        XCTAssertEqual(far.shown, SIMD2(500, 0))
    }

    #if os(macOS)
    func testTheStepsOfATrackpadsScroll() {
        XCTAssertEqual(TrackpadScrollStep(phase: .mayBegin, momentumPhase: []), .began)
        XCTAssertEqual(TrackpadScrollStep(phase: .changed, momentumPhase: []), .moved)
        XCTAssertEqual(TrackpadScrollStep(phase: .ended, momentumPhase: []), .lifted)
        XCTAssertEqual(TrackpadScrollStep(phase: [], momentumPhase: .changed), .coasting)
        XCTAssertEqual(TrackpadScrollStep(phase: [], momentumPhase: .ended), .coastingEnded)
        XCTAssertNil(TrackpadScrollStep(phase: [], momentumPhase: []), "a wheel")
    }
    #endif
}

@MainActor
final class CanvasSessionMotionTests: XCTestCase {
    private var vault: URL?

    override func tearDown() async throws {
        if let vault { try? FileManager.default.removeItem(at: vault) }
    }

    /// One text card from (0, 0), 200 by 100, in a view 800 by 600 that shows the board from (-100, -100).
    private func openSession() async throws -> CanvasSession {
        let json = "{\"nodes\":[{\"id\":\"9000000000000001\",\"type\":\"text\",\"x\":0,\"y\":0,\"width\":200,\"height\":100,\"text\":\"One\"}],\"edges\":[]}"
        let root = try TemporaryVault.make(prefix: "CanvasMotion", for: self).root
        vault = root
        let canvasPath = try VaultPath("Board.canvas")
        try Data(json.utf8).write(to: root.appendingPathComponent(canvasPath.rawValue))
        let store = VaultStore(root: root)
        let deviceDefaults = try IsolatedDeviceState.make(prefix: "CanvasSessionMotionTests", for: self).preferences
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: deviceDefaults) { _ in }
        session.viewSize = CGSize(width: 800, height: 600)
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        return session
    }

    func testAPinchPastTheLimitStretchesAndSpringsBack() async throws {
        let session = try await openSession()
        session.beginPinch()
        session.continuePinch(by: 100, around: CGPoint(x: 200, y: 150))
        XCTAssertGreaterThan(session.viewport.scale, CanvasViewport.maximumScale)
        session.endPinch()
        var frame = Date(timeIntervalSinceReferenceDate: 0)
        for _ in 0..<600 where session.isCameraMoving {
            frame += 1.0 / 60
            session.advanceFrame(to: frame)
        }
        XCTAssertFalse(session.isCameraMoving)
        XCTAssertEqual(session.viewport.scale, CanvasViewport.maximumScale, accuracy: 0.001)
        XCTAssertEqual(session.viewport.boardPoint(forViewPoint: CGPoint(x: 200, y: 150)).x, 100, accuracy: 0.001)
    }

    func testMomentumArrivingAfterTheSpringBackMovesNothing() async throws {
        let session = try await openSession()
        session.scrollByTrackpad(by: CGSize(width: 900, height: 0), step: .began, seconds: 0)
        session.scrollByTrackpad(by: .zero, step: .lifted, seconds: 0)
        var frame = Date(timeIntervalSinceReferenceDate: 0)
        for _ in 0..<600 where session.isTrackpadPanReturning {
            frame += 1.0 / 60
            session.advanceFrame(to: frame)
        }
        let settled = session.viewport.origin
        session.scrollByTrackpad(by: CGSize(width: 40, height: 0), step: .coasting, seconds: 1.0 / 60)
        XCTAssertEqual(session.viewport.origin, settled)
        // The next touch moves the board again.
        session.scrollByTrackpad(by: CGSize(width: -20, height: 0), step: .began, seconds: 0)
        XCTAssertNotEqual(session.viewport.origin, settled)
    }

    func testThePointerShowsWhatADragWouldTakeHoldOf() async throws {
        let session = try await openSession()
        let middle = CGPoint(x: 200, y: 150), beside = CGPoint(x: 700, y: 500)
        XCTAssertNil(session.pointerCursor(atViewPoint: middle), "Reading, the card keeps its own pointer.")
        XCTAssertEqual(session.pointerCursor(atViewPoint: beside), .openHand)
        session.isWriting = true
        XCTAssertEqual(session.pointerCursor(atViewPoint: middle), .openHand)
        XCTAssertNil(session.pointerCursor(atViewPoint: beside), "A drag there selects.")
        session.selectedNodeIdentifiers = ["9000000000000001"]
        XCTAssertEqual(session.pointerCursor(atViewPoint: CGPoint(x: 300, y: 200)), .resize(.bottomRight))
        XCTAssertEqual(session.pointerCursor(atViewPoint: CGPoint(x: 300 + CanvasSession.TouchMetrics.connectionDotDistance, y: 150)), .link)
    }

    func testTheGraphsPointer() {
        XCTAssertEqual(GraphPointerShape.cursor(isDragging: true, isOverNode: true), .closedHand)
        XCTAssertEqual(GraphPointerShape.cursor(isDragging: false, isOverNode: true), .link)
        XCTAssertEqual(GraphPointerShape.cursor(isDragging: false, isOverNode: false), .openHand)
    }
}
