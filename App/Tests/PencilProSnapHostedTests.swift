/**
 * File: PencilProSnapHostedTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Snaps felt in the Apple Pencil Pro, in the running app: turning a picture's frame by its handle or by
 *              two fingers to a quarter turn, and moving a canvas card until it lines up with another, each ask for the
 *              canvas alignment feedback once, from the view that snapped, at the point of the snap.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class PencilProSnapHostedTests: XCTestCase {
    /// What a player was asked to play, instead of the device.
    @MainActor
    private final class HapticRecorder {
        var played: [(kind: HapticFeedbackKind, view: UIView, point: CGPoint)] = []
        private var seconds: Double = 0

        /// A player for a view that records; its clock moves a second per moment, so pacing lets every one through.
        func player(for view: UIView) -> HapticPlayer {
            HapticPlayer(view: view, currentSeconds: { [unowned self] in
                self.seconds += 1
                return self.seconds
            }, output: { [unowned self] kind, view, point in self.played.append((kind, view, point)) })
        }
    }

    private var windows: [UIWindow] = []
    private var locations: [URL] = []

    override func setUp() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        XCTAssertEqual(UIDevice.current.userInterfaceIdiom, .pad, "The canvas feedback reaches the Apple Pencil Pro on an iPad; the hosted suite runs on one.")
    }

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        for location in locations { try? FileManager.default.removeItem(at: location) }
        locations = []
    }

    func testTurningAFrameByItsHandleToAQuarterTurnIsFeltOnceAtTheHandle() async throws {
        let (frameView, window) = try framedPicture()
        let recorder = HapticRecorder()
        frameView.snapHaptics = recorder.player(for: frameView)
        let middle = try XCTUnwrap(frameView.superview).convert(frameView.center, to: window)
        let handle = frameView.convert(CGPoint(x: frameView.bounds.midX, y: frameView.bounds.minY - 26), to: window)
        let radius = hypot(handle.x - middle.x, handle.y - middle.y)

        // The finger goes a quarter of the way around, clockwise, from above the frame to a little past its right: the
        // turn is measured from where the drag is recognized, a few degrees after the finger lands.
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [handle])
        await touches.hold(seconds: 0.03)
        for degrees in stride(from: -87.0, through: 6, by: 3) {
            let angle = degrees * .pi / 180
            await touches.slide(to: [CGPoint(x: middle.x + radius * cos(angle), y: middle.y + radius * sin(angle))], steps: 1)
        }
        touches.end()

        XCTAssertEqual(frameView.rotation, .pi / 2, accuracy: 0.0001, "Snapped to a quarter turn.")
        XCTAssertEqual(recorder.played.count, 1, "Felt once, entering the quarter turn; the straight start is not felt.")
        let played = try XCTUnwrap(recorder.played.first)
        XCTAssertEqual(played.kind, .canvasAlignment, "The Apple Pencil Pro's alignment feedback.")
        XCTAssertTrue(played.view === frameView, "From the frame that snapped.")
        XCTAssertTrue(frameView.bounds.insetBy(dx: -80, dy: -80).contains(played.point), "At the handle, beside the frame: \(played.point)")
    }

    func testTurningAFrameWithTwoFingersToAQuarterTurnIsFeltBetweenTheFingers() throws {
        let (frameView, _) = try framedPicture()
        let recorder = HapticRecorder()
        frameView.snapHaptics = recorder.player(for: frameView)
        let gesture = SelectionFrameTwoFingerGesture(frameView: frameView)
        let middle = frameView.center
        gesture.begin(fingersMiddle: middle)
        gesture.change(fingersMiddle: middle, scale: 1, turn: 0.3)
        XCTAssertTrue(recorder.played.isEmpty, "17° is free.")
        gesture.change(fingersMiddle: middle, scale: 1, turn: .pi / 2 - 0.03)
        gesture.change(fingersMiddle: middle, scale: 1, turn: .pi / 2 + 0.02)
        gesture.end()
        XCTAssertEqual(recorder.played.count, 1)
        let played = try XCTUnwrap(recorder.played.first)
        XCTAssertEqual(played.kind, .canvasAlignment)
        XCTAssertTrue(played.view === frameView)
        let expected = frameView.convert(middle, from: frameView.superview)
        XCTAssertEqual(played.point.x, expected.x, accuracy: 1)
        XCTAssertEqual(played.point.y, expected.y, accuracy: 1)
    }

    func testMovingACanvasCardUntilItLinesUpWithAnotherIsFeltOnce() async throws {
        let (session, controller, window) = try await canvasBoard()
        session.isWriting = true
        let (snappedToGrid, snappedToObjects) = (session.snapsToGrid, session.snapsToObjects)
        defer { session.snapsToGrid = snappedToGrid; session.snapsToObjects = snappedToObjects }
        session.snapsToGrid = false
        session.snapsToObjects = true
        let recorder = HapticRecorder()
        controller.haptics = recorder.player(for: controller.view)
        let second = try XCTUnwrap(session.file.node(withIdentifier: "5000000000000002"))
        let frame = session.viewport.viewFrame(forBoardFrame: second.frame)
        // Drag the second card up from 80 points below the first card's top: its top crosses the first's.
        let start = controller.view.convert(CGPoint(x: frame.midX, y: frame.midY), to: window)
        let lift = session.viewport.scale * 80
        await SynthesizedTouches(window: window).drag(from: start, to: CGPoint(x: start.x + 1, y: start.y - lift - 40), steps: 30, stepSeconds: 0.016,
                                                      holdSeconds: 0.1)
        let alignments = recorder.played.filter { played in played.kind == .canvasAlignment }
        XCTAssertFalse(alignments.isEmpty, "The card's top met the first card's top on the way.")
        XCTAssertTrue(alignments.allSatisfy { played in played.view === controller.view })
    }

    // MARK: Helpers

    /// A turnable frame of 200 by 120 points in the middle of a window.
    private func framedPicture() throws -> (SelectionFrameView, UIWindow) {
        let controller = UIViewController()
        controller.view.backgroundColor = .white
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        let frameView = SelectionFrameView(frame: .zero)
        controller.view.addSubview(frameView)
        frameView.allowsRotation = true
        frameView.unrotatedFrame = CGRect(x: window.bounds.midX - 100, y: window.bounds.midY - 60, width: 200, height: 120)
        frameView.layoutIfNeeded()
        return (frameView, window)
    }

    /// A board whose second card stands 80 points lower than the first, shown in the workspace's panes.
    private func canvasBoard() async throws -> (CanvasSession, CanvasBoardViewController, UIWindow) {
        let directory = hostedTemporaryLocation(named: "PencilProSnapCanvas")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        locations.append(directory)
        let board = "{\n\t\"nodes\":[\n"
            + "\t\t{\"id\":\"5000000000000001\",\"type\":\"text\",\"text\":\"First\",\"x\":0,\"y\":0,\"width\":240,\"height\":120},\n"
            + "\t\t{\"id\":\"5000000000000002\",\"type\":\"text\",\"text\":\"Second\",\"x\":400,\"y\":80,\"width\":240,\"height\":120}\n"
            + "\t],\n\t\"edges\":[]\n}"
        try Data(board.utf8).write(to: directory.appendingPathComponent("Board.canvas"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathExtension("index").appendingPathComponent("index.sqlite"))
        locations.append(directory.appendingPathExtension("index"))
        _ = try await index.reconcile(root: directory)
        workspace.index = index
        workspace.hasCompletedIndexScan = true
        let path = try VaultPath("Board.canvas")
        await workspace.open(path)
        let tabID = try XCTUnwrap(workspace.layout.tabID(showing: path), workspace.errorMessage ?? "")
        let session = try XCTUnwrap(workspace.document(for: tabID).canvasSession)
        let hosting = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = hosting
        window.makeKeyAndVisible()
        windows.append(window)
        try await waitUntil("the board") { self.boardController(in: hosting) != nil }
        let controller = try XCTUnwrap(boardController(in: hosting))
        try await waitUntil { session.viewSize.width > 0 }
        return (session, controller, window)
    }

    private func boardController(in controller: UIViewController) -> CanvasBoardViewController? {
        if let boardController = controller as? CanvasBoardViewController { return boardController }
        for child in controller.children { if let found = boardController(in: child) { return found } }
        return nil
    }
}
#endif
