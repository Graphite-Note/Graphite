/**
 * File: CanvasSessionPanGlideTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: A pan of the canvas board on the phone: held by a rubber band past the cards, carried on when the
 *              finger lets go, and the same plain pan elsewhere.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
import CoreGraphics
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class CanvasSessionPanGlideTests: XCTestCase {
    private var vault: URL!
    private var store: VaultStore!
    private var canvasPath: VaultPath!
    private var deviceDefaults: UserDefaults!

    /// Two cards, from 0 to 650 across and 0 to 200 down.
    private let board = "{\"nodes\":[\n"
        + "{\"id\":\"1000000000000001\",\"type\":\"text\",\"text\":\"First\",\"x\":0,\"y\":0,\"width\":250,\"height\":200},\n"
        + "{\"id\":\"1000000000000002\",\"type\":\"text\",\"text\":\"Second\",\"x\":400,\"y\":0,\"width\":250,\"height\":200}\n"
        + "],\"edges\":[]}"

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "CanvasPanGlide", for: self).root
        canvasPath = try VaultPath("Board.canvas")
        try Data(board.utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        store = VaultStore(root: vault)
        deviceDefaults = try IsolatedDeviceState.make(prefix: "CanvasSessionPanGlideTests", for: self).preferences
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: vault)
    }

    private func openSession(glidesPans: Bool) async throws -> CanvasSession {
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: deviceDefaults) { _ in }
        session.viewSize = CGSize(width: 390, height: 700)
        session.setViewport(CanvasViewport(scale: 1, origin: .zero), animated: false)
        session.glidesPans = glidesPans
        return session
    }

    func testWithoutTheGlideAPanMovesTheBoardByExactlyWhatTheFingerMoved() async throws {
        let session = try await openSession(glidesPans: false)
        session.beginPanGlide()
        session.panBoard(byViewTranslation: CGSize(width: 40, height: -10))
        XCTAssertEqual(session.viewport.origin.x, -40, accuracy: 0.001)
        XCTAssertEqual(session.viewport.origin.y, 10, accuracy: 0.001)
        XCTAssertFalse(session.endPanGlide(velocity: CGSize(width: 900, height: 0)), "nothing coasts")
    }

    func testPulledPastTheCardsTheBoardFollowsLessThanTheFinger() async throws {
        let session = try await openSession(glidesPans: true)
        session.beginPanGlide()
        // The cards end at 650; keeping 96 points in view allows the origin 96 - 650 = -554 points on screen at most to the left.
        session.panBoard(byViewTranslation: CGSize(width: -900, height: 0))
        let drawnAt = -session.viewport.origin.x
        XCTAssertLessThan(drawnAt, -554, "it went past the edge")
        XCTAssertGreaterThan(drawnAt, -554 - PanGlide.rubberBandCeiling, "but the band held it")
    }

    func testAFlickCoastsOnAndStopsInsideTheCards() async throws {
        let session = try await openSession(glidesPans: true)
        session.beginPanGlide()
        session.panBoard(byViewTranslation: CGSize(width: -20, height: 0))
        XCTAssertTrue(session.endPanGlide(velocity: CGSize(width: -600, height: 0)))
        XCTAssertTrue(session.isGlidingPan)
        let handedOverAt = session.viewport.origin.x
        var frames = 0
        while session.advancePanGlide(by: 1.0 / 60), frames < 600 { frames += 1 }
        XCTAssertFalse(session.isGlidingPan)
        XCTAssertGreaterThan(session.viewport.origin.x, handedOverAt + 100, "the board went on in the flick's direction")
        XCTAssertLessThan(frames, 600)
    }

    func testAFingerTakingTheBoardWhileItCoastsStopsItWhereItIs() async throws {
        let session = try await openSession(glidesPans: true)
        session.beginPanGlide()
        XCTAssertTrue(session.endPanGlide(velocity: CGSize(width: -800, height: 0)))
        session.advancePanGlide(by: 0.1)
        let caughtAt = session.viewport.origin
        session.beginPanGlide()
        XCTAssertFalse(session.isGlidingPan)
        XCTAssertEqual(session.advancePanGlide(by: 1), false)
        XCTAssertEqual(session.viewport.origin, caughtAt)
    }

    func testReduceMotionPutsTheBoardAtItsEdgeAtOnce() async throws {
        let session = try await openSession(glidesPans: true)
        session.beginPanGlide()
        session.panBoard(byViewTranslation: CGSize(width: -900, height: 0))
        XCTAssertFalse(session.endPanGlide(velocity: CGSize(width: -900, height: 0), isReduceMotionOn: true))
        XCTAssertEqual(-session.viewport.origin.x, -554, accuracy: 0.01)
    }
}
