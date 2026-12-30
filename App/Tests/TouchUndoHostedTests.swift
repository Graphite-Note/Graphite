/**
 * File: TouchUndoHostedTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Undo by touch on the iPad, in the running app: a two-finger tap undoes and a three-finger tap redoes the
 *              last stroke of a PDF and of a drawing, while a short scroll, a quick pinch, a tap with the Pencil down
 *              and a tap with the setting off do nothing, and a tap while Apple Pencil writes in the other hand waits
 *              for the Pencil to lift; and iPadOS's own undo gestures, which act on the first responder's undo
 *              manager, undo and redo in the note's, the PDF's, the drawing's and the canvas board's history, and
 *              `undo:` and `redo:` sent from the first responder reach its history.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PencilKit
import PDFKit
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

@MainActor
final class TouchUndoHostedTests: XCTestCase {
    private var windows: [UIWindow] = []
    private var locations: [URL] = []
    /// The setting, kept apart from the device's own.
    private var preferences: UserDefaults!

    override func setUp() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        XCTAssertEqual(UIDevice.current.userInterfaceIdiom, .pad, "Undo by touch is the iPad's; the hosted suite runs on an iPad.")
        preferences = try IsolatedDeviceState.make(prefix: "TouchUndoHostedTests", for: self).preferences
        PencilActivity.forgetPencil()
        try await waitUntilThePencilIsAway()
    }

    override func tearDown() async throws {
        PencilActivity.forgetPencil()
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        for location in locations { try? FileManager.default.removeItem(at: location) }
        locations = []
    }

    // MARK: A PDF

    func testOnAPDFATwoFingerTapUndoesTheLastStrokeAndAThreeFingerTapRedoesIt() async throws {
        let (session, pdfView, page) = try await pdfWithOneStroke()
        let window = try XCTUnwrap(pdfView.window)
        let middle = visibleMiddle(of: pdfView)

        // A page just laid out may still be settling; fingers landing then stop it rather than tap.
        try await waitUntilStill(try XCTUnwrap(touchUndoTaps(on: pdfView)))
        await tap(fingers: 2, around: middle, in: window)
        try await waitUntil("the stroke is undone") { self.inkCount(on: page) == 0 }
        XCTAssertTrue(session.undoAvailability.canRedo)
        let banner = try XCTUnwrap(window.subviews.first { view in view.accessibilityIdentifier == TouchUndoBanner.accessibilityIdentifier })
        XCTAssertTrue(banner.accessibilityLabel?.hasPrefix("Undo") == true, banner.accessibilityLabel ?? "")
        attachScreenshot(of: window, named: "Two-finger tap undid the stroke on a PDF")

        await tap(fingers: 3, around: middle, in: window)
        XCTAssertEqual(inkCount(on: page), 0, "The redo waits for a possible second tap of iPadOS's three-finger double tap.")
        try await waitUntil("the stroke is redone") { self.inkCount(on: page) == 1 }
    }

    func testOnAPDFAShortTwoFingerScrollAQuickPinchAndATapWithThePencilDownDoNotUndo() async throws {
        let (session, pdfView, page) = try await pdfWithOneStroke()
        let window = try XCTUnwrap(pdfView.window)
        let middle = visibleMiddle(of: pdfView)
        let left = CGPoint(x: middle.x - 40, y: middle.y), right = CGPoint(x: middle.x + 40, y: middle.y)

        let recognizer = try XCTUnwrap(touchUndoTaps(on: pdfView))

        // A two-finger scroll of 40 points, in a tenth of a second.
        await SynthesizedTouches(window: window).move(paths: [(left, CGPoint(x: left.x, y: left.y - 40)), (right, CGPoint(x: right.x, y: right.y - 40))],
                                                      steps: 5, stepSeconds: 0.016, holdSeconds: 0)
        assertStillDrawn(page, session, "A short two-finger scroll does not undo.")

        // A pinch opening 4 points on each side, in a tenth of a second: each finger within a tap's drift.
        try await waitUntilStill(recognizer)
        await SynthesizedTouches(window: window).move(paths: [(left, CGPoint(x: left.x - 4, y: left.y)), (right, CGPoint(x: right.x + 4, y: right.y))],
                                                      steps: 4, stepSeconds: 0.016, holdSeconds: 0)
        assertStillDrawn(page, session, "A quick pinch does not undo.")

        // Apple Pencil on the page in the other hand.
        try await waitUntilStill(recognizer)
        let pencil = putPencilDown()
        await tap(fingers: 2, around: middle, in: window)
        assertStillDrawn(page, session, "A two-finger tap while the Pencil is down does not undo.")
        liftPencil(pencil)
        try await waitUntilThePencilIsAway()

        // Turned off in Settings.
        preferences.set(false, forKey: TouchUndoPreference.key)
        await tap(fingers: 2, around: middle, in: window)
        assertStillDrawn(page, session, "With the setting off, a two-finger tap does nothing.")

        // And on again, the same tap undoes.
        preferences.set(true, forKey: TouchUndoPreference.key)
        await tap(fingers: 2, around: middle, in: window)
        try await waitUntil("the stroke is undone") { self.inkCount(on: page) == 0 }
    }

    /// HUNT-422: a palm landing between two strokes, the Pencil just lifted, tapped with two fingers and undid the
    /// writing. With palm rejection on, fingers then are the writing hand, as they are for the page's scrolling.
    func testOnAPDFAPalmLandingJustAfterAStrokeDoesNotUndo() async throws {
        let restorePalmRejection = HostedDevicePreferences.set(true, forKey: PalmRejectionPreference.key)
        defer { restorePalmRejection() }
        let (session, pdfView, page) = try await pdfWithOneStroke()
        let window = try XCTUnwrap(pdfView.window)
        let middle = visibleMiddle(of: pdfView)
        try await waitUntilStill(try XCTUnwrap(touchUndoTaps(on: pdfView)))

        // The Pencil lifts from a stroke, and the hand lands and lifts at once.
        let pencilFollower = PencilActivityRecognizer(target: nil, action: nil)
        let pencil = StandInTouch(type: .pencil, phase: .began, timestamp: PencilActivity.now)
        pencilFollower.touchesBegan([pencil], with: UIEvent())
        pencil.standInPhase = .ended
        pencil.standInTimestamp = PencilActivity.now
        pencilFollower.touchesEnded([pencil], with: UIEvent())
        XCTAssertFalse(PencilActivity.isPencilTouching(at: PencilActivity.now), "The Pencil is off the page.")
        await tap(fingers: 2, around: middle, in: window)
        assertStillDrawn(page, session, "A palm landing just after a stroke does not undo.")

        // The Pencil put away, the other hand's two fingers undo.
        PencilActivity.forgetPencil()
        try await waitUntilThePencilIsAway()
        await tap(fingers: 2, around: middle, in: window)
        try await waitUntil("the stroke is undone") { self.inkCount(on: page) == 0 }
    }

    /// Two hands, every touch through UIKit's own event path: Apple Pencil's touch stays down on the page while two
    /// fingers of the other hand land beside it and lift, and nothing is taken back, since fingers landing while the
    /// Pencil touches are the writing hand; the Pencil lifted and held off the page, the same two fingers undo.
    func testOnAPDFATwoFingerTapWhileThePencilWritesInTheOtherHandWaitsForThePencilToLift() async throws {
        guard SynthesizedTouches.canMakePencilTouches else { return XCTFail("UIKit no longer lets a made touch be Apple Pencil's.") }
        let restorePalmRejection = HostedDevicePreferences.set(false, forKey: PalmRejectionPreference.key)
        defer { restorePalmRejection() }
        let (session, pdfView, page) = try await pdfWithOneStroke()
        let window = try XCTUnwrap(pdfView.window)
        let middle = visibleMiddle(of: pdfView)
        try await waitUntilStill(try XCTUnwrap(touchUndoTaps(on: pdfView)))

        // The Pencil writes, left of the middle.
        let hands = SynthesizedTouches(window: window, touchType: .pencil)
        let pencilStart = CGPoint(x: middle.x - 160, y: middle.y + 80)
        hands.begin(at: [pencilStart])
        await hands.slide(to: [CGPoint(x: pencilStart.x + 30, y: pencilStart.y + 4)], steps: 4)
        XCTAssertTrue(PencilActivity.isPencilTouching(at: PencilActivity.now), "The page heard the Pencil land.")

        // Two fingers of the other hand land right of the middle and lift, the Pencil still on the page.
        hands.land(at: [CGPoint(x: middle.x + 90, y: middle.y), CGPoint(x: middle.x + 150, y: middle.y)], touchType: .direct)
        await hands.hold(seconds: 0.05)
        hands.lift(last: 2)
        XCTAssertTrue(PencilActivity.isPencilTouching(at: PencilActivity.now), "The Pencil stayed down through the tap.")
        assertStillDrawn(page, session, "A two-finger tap while the Pencil writes does not undo.")
        XCTAssertNil(window.subviews.first { view in view.accessibilityIdentifier == TouchUndoBanner.accessibilityIdentifier }, "No banner.")

        // The Pencil writes on and lifts; held off the page, the other hand's two fingers undo.
        await hands.slide(to: [CGPoint(x: pencilStart.x + 60, y: pencilStart.y + 8)], steps: 4)
        hands.end()
        XCTAssertFalse(PencilActivity.isPencilTouching(at: PencilActivity.now), "The Pencil is off the page.")
        try await waitUntil("the Pencil's step is closed") { session.undoManager.groupingLevel == 0 }
        let inkBeforeTheTap = inkCount(on: page)
        await tap(fingers: 2, around: middle, in: window)
        try await waitUntil("the last step is undone") { self.inkCount(on: page) == inkBeforeTheTap - 1 }
        XCTAssertTrue(session.undoAvailability.canRedo)
    }

    func testOnAPDFThePagesScrollingAndZoomingStillTakeTheirFingers() async throws {
        let (_, pdfView, _) = try await pdfWithOneStroke()
        let coordinator = try XCTUnwrap(pdfView.annotationCoordinator)
        let taps = try XCTUnwrap(coordinator.touchUndoTaps, "Installed on the iPad.")
        XCTAssertFalse(taps.recognizer.cancelsTouchesInView)
        XCTAssertFalse(taps.recognizer.delaysTouchesBegan)
        XCTAssertFalse(taps.recognizer.delaysTouchesEnded)
        XCTAssertEqual(taps.recognizer.allowedTouchTypes, [NSNumber(value: UITouch.TouchType.direct.rawValue)], "Fingers only: the Pencil writes.")
        let scrollView = try XCTUnwrap(pdfView.pagesScrollView)
        for scrolling in [scrollView.panGestureRecognizer, scrollView.pinchGestureRecognizer].compactMap({ recognizer in recognizer }) {
            XCTAssertFalse(taps.recognizer.canPrevent(scrolling))
            XCTAssertFalse(taps.recognizer.canBePrevented(by: scrolling))
        }
    }

    // MARK: A drawing

    func testInADrawingATwoFingerTapUndoesTheLastStrokeAndAThreeFingerTapRedoesIt() async throws {
        let (canvas, host) = try await drawingWithOneStroke()
        let window = try XCTUnwrap(canvas.window)
        let middle = canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: window)

        // A short scroll first, which leaves the stroke.
        await SynthesizedTouches(window: window).move(paths: [(CGPoint(x: middle.x - 40, y: middle.y), CGPoint(x: middle.x - 40, y: middle.y - 30)),
                                                             (CGPoint(x: middle.x + 40, y: middle.y), CGPoint(x: middle.x + 40, y: middle.y - 30))],
                                                      steps: 4, stepSeconds: 0.016, holdSeconds: 0)
        XCTAssertEqual(canvas.drawing.strokes.count, 1, "A short two-finger scroll does not undo.")

        try await waitUntilStill(try XCTUnwrap(touchUndoTaps(on: canvas)))
        await tap(fingers: 2, around: middle, in: window)
        try await waitUntil("the stroke is undone") { canvas.drawing.strokes.isEmpty }
        XCTAssertTrue(host.undoManager?.canRedo == true)
        attachScreenshot(of: window, named: "Two-finger tap undid the stroke of a drawing")

        await tap(fingers: 3, around: middle, in: window)
        try await waitUntil("the stroke is redone") { canvas.drawing.strokes.count == 1 }
    }

    // MARK: iPadOS's own undo gestures

    /// The system's three-finger swipe and double tap undo through the first responder's undo
    /// manager (`editingInteractionConfiguration`): while a PDF is written on, that is its own history.
    func testTheSystemsUndoGesturesReachThePDFsHistory() async throws {
        let (session, _, page) = try await pdfWithOneStroke()
        try await waitUntil("the PDF holds first responder") { self.firstResponder()?.undoManager === session.undoManager }
        let responder = try XCTUnwrap(firstResponder())
        XCTAssertEqual(responder.editingInteractionConfiguration, .default, "The system's undo gestures are on.")
        responder.undoManager?.undo()
        XCTAssertEqual(inkCount(on: page), 0)
        responder.undoManager?.redo()
        XCTAssertEqual(inkCount(on: page), 1)
    }

    func testTheSystemsUndoGesturesReachTheDrawingsHistory() async throws {
        let (canvas, host) = try await drawingWithOneStroke()
        try await waitUntil("the drawing holds first responder") { self.firstResponder() === host }
        let responder = try XCTUnwrap(firstResponder())
        XCTAssertEqual(responder.editingInteractionConfiguration, .default)
        XCTAssertTrue(responder.undoManager?.canUndo == true)
        responder.undoManager?.undo()
        try await waitUntil("the stroke is undone") { canvas.drawing.strokes.isEmpty }
        // The three-finger swipe to the right redoes, through the same undo manager.
        XCTAssertTrue(responder.undoManager?.canRedo == true)
        responder.undoManager?.redo()
        try await waitUntil("the stroke is redone") { canvas.drawing.strokes.count == 1 }
    }

    /// In a note, the first responder is the text view written in, and its undo manager holds the note's typing: the
    /// three-finger swipe to the left and the double tap undo it, the swipe to the right redoes it.
    func testTheSystemsUndoGesturesReachTheNotesHistory() async throws {
        let (editor, session) = try await noteBeingWritten("Week 1")
        editor.selectedRange = NSRange(location: (editor.text as NSString).length, length: 0)
        editor.insertText(" reading list")
        try await waitUntil("the typing is kept") { session.text.hasPrefix("Week 1 reading list") }
        try await waitUntil("the typing's step is closed") { editor.undoManager?.canUndo == true && editor.undoManager?.groupingLevel == 0 }
        let responder = try XCTUnwrap(firstResponder())
        XCTAssertTrue(responder === editor, "The note's text view holds first responder.")
        XCTAssertEqual(responder.editingInteractionConfiguration, .default, "The system's undo gestures are on.")
        responder.undoManager?.undo()
        try await waitUntil("the typing is undone") { !session.text.contains("reading list") }
        XCTAssertTrue(responder.undoManager?.canRedo == true)
        responder.undoManager?.redo()
        try await waitUntil("the typing is redone") { session.text.hasPrefix("Week 1 reading list") }
    }

    /// The board had no first responder: the system's gestures reached nothing. A touch on the
    /// board written on now gives its history first responder; reading leaves it alone.
    func testTheSystemsUndoGesturesReachTheCanvasBoardsHistoryOnceTheBoardIsTouched() async throws {
        let (session, board, window) = try await canvasBoard()
        session.isWriting = true
        let firstCard = try XCTUnwrap(session.file.node(withIdentifier: "4000000000000001"))
        let start = center(of: firstCard, in: session)
        // A card moved, by the session as a drag would.
        session.beginDrag(atViewPoint: start)
        session.continueDrag(translation: CGSize(width: 0, height: 160), atViewPoint: CGPoint(x: start.x, y: start.y + 160))
        session.endDrag()
        XCTAssertTrue(session.undoAvailability.canUndo)
        let movedFrame = try XCTUnwrap(session.file.node(withIdentifier: firstCard.id)?.frame)
        XCTAssertNotEqual(movedFrame, firstCard.frame)

        // A tap on an empty part of the board.
        let empty = board.convert(CGPoint(x: board.bounds.maxX - 60, y: board.bounds.maxY - 60), to: window)
        await tap(fingers: 1, around: empty, in: window)
        try await waitUntil("the board's history holds first responder") { self.firstResponder()?.undoManager === session.undoManager }
        let responder = try XCTUnwrap(firstResponder())
        XCTAssertEqual(responder.editingInteractionConfiguration, .default)
        // Edit > Undo and Command-Z send undo: from the first responder, which must take it rather than pass it on.
        XCTAssertTrue(UIApplication.shared.sendAction(#selector(HistoryResponderView.undo(_:)), to: nil, from: nil, for: nil))
        XCTAssertEqual(session.file.node(withIdentifier: firstCard.id)?.frame, firstCard.frame, "The system's undo moved the card back.")
        // The three-finger swipe to the right, Edit > Redo and Shift-Command-Z send redo:.
        XCTAssertTrue(responder.canPerformAction(#selector(HistoryResponderView.redo(_:)), withSender: nil))
        XCTAssertTrue(UIApplication.shared.sendAction(#selector(HistoryResponderView.redo(_:)), to: nil, from: nil, for: nil))
        XCTAssertEqual(session.file.node(withIdentifier: firstCard.id)?.frame, movedFrame, "The system's redo moved the card again.")
        responder.undoManager?.undo()
        XCTAssertEqual(session.file.node(withIdentifier: firstCard.id)?.frame, firstCard.frame, "The undo manager the gestures use moves it back.")
        responder.undoManager?.redo()
        XCTAssertEqual(session.file.node(withIdentifier: firstCard.id)?.frame, movedFrame)

        session.isWriting = false
        XCTAssertFalse(responder.undoManager === session.undoManager, "While reading, the board's history is not offered.")
    }

    /// The file list's responder after a deletion: Edit > Undo and Command-Z send `undo:` and `redo:` from the first
    /// responder, and UIKit had passed them on to SwiftUI's hosting controller, which took nothing back.
    func testUndoAndRedoSentFromTheFirstResponderReachItsHistory() async throws {
        let history = UndoManager()
        let steps = UndoneSteps()
        history.registerUndo(withTarget: steps) { steps in steps.count += 1 }
        history.setActionName("Delete “Reading list”")
        let controller = try host(AnyView(Color.clear))
        let responder = HistoryResponderView(frame: .zero)
        responder.history = { history }
        controller.view.addSubview(responder)
        XCTAssertTrue(responder.becomeFirstResponder())
        XCTAssertTrue(responder.canPerformAction(#selector(HistoryResponderView.undo(_:)), withSender: nil))
        XCTAssertFalse(responder.canPerformAction(#selector(HistoryResponderView.redo(_:)), withSender: nil), "Nothing to redo yet.")
        XCTAssertTrue(UIApplication.shared.sendAction(#selector(HistoryResponderView.undo(_:)), to: nil, from: nil, for: nil))
        XCTAssertEqual(steps.count, 1)
        XCTAssertFalse(responder.canPerformAction(#selector(HistoryResponderView.undo(_:)), withSender: nil), "The one step was taken back.")
        responder.resignFirstResponder()
    }

    // MARK: Helpers

    /// A one-page notebook, shown alone and written on, with one stroke recorded in its history.
    private func pdfWithOneStroke() async throws -> (PDFSession, GraphitePDFDisplayView, PDFPage) {
        let location = try makeHostedBlankNotebook(named: "TouchUndo", pageCount: 1)
        locations.append(location)
        let session = try await PDFSession.open(location)
        session.isWriting = true
        _ = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }))
        let page = try XCTUnwrap(session.document.page(at: 0))
        func coordinator() -> PDFAnnotationCoordinator? { (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator }
        try await waitUntil("the page's canvas") { coordinator()?.editingCanvas(for: page) != nil }
        let canvas = try XCTUnwrap(coordinator()?.editingCanvas(for: page))
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 120)])
        try await waitUntil("the stroke is recorded") { self.inkCount(on: page) == 1 && session.undoAvailability.canUndo }
        // The stroke's own event ends, which closes its step, before the taps.
        try await waitUntil("the stroke's step is closed") { session.undoManager.groupingLevel == 0 }
        let pdfView = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        try useOwnPreferences(on: pdfView)
        return (session, pdfView, page)
    }

    /// A new drawing, with one stroke recorded in its history, and the drawing's first responder.
    private func drawingWithOneStroke() async throws -> (InfiniteCanvasView, PencilToolPickerHostView) {
        let request = DrawingEditorRequest(target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
                                           title: "Touch Undo", initialStrokeData: Data(), canvasWidth: 760, background: .white, format: .png)
        let controller = try host(AnyView(DrawingEditor(request: request, save: { _, _ in },
                                                        exportCopy: { _, _ in throw CocoaError(.featureUnsupported) }, preserveDraft: { _ in }, removeDraft: {})))
        try await waitUntil("the drawing's canvas") { !self.descendants(of: controller.view, matching: InfiniteCanvasView.self).isEmpty }
        let canvas = try XCTUnwrap(descendants(of: controller.view, matching: InfiniteCanvasView.self).first)
        try await waitUntil { canvas.zoomScale > 0 && canvas.bounds.width > 0 }
        let host = try XCTUnwrap(descendants(of: canvas, matching: PencilToolPickerHostView.self).first)
        let middle = CGPoint(x: canvas.bounds.midX / canvas.zoomScale, y: canvas.bounds.midY / canvas.zoomScale)
        canvas.drawing = PKDrawing(strokes: [stroke(atHeight: middle.y, startingAt: middle.x - 50)])
        try await waitUntil("the stroke is recorded") { host.undoManager?.canUndo == true }
        try await waitUntil("the stroke's step is closed") { host.undoManager?.groupingLevel == 0 }
        try useOwnPreferences(on: canvas)
        return (canvas, host)
    }

    /// A note shown in the workspace's panes, its text view written in.
    private func noteBeingWritten(_ text: String) async throws -> (MarkdownTextView, MarkdownSession) {
        let directory = hostedTemporaryLocation(named: "TouchUndoNote")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        locations.append(directory)
        try Data(text.utf8).write(to: directory.appendingPathComponent("Note.md"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathExtension("index").appendingPathComponent("index.sqlite"))
        locations.append(directory.appendingPathExtension("index"))
        _ = try await index.reconcile(root: directory)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        let path = try VaultPath("Note.md")
        await workspace.open(path)
        let tabID = try XCTUnwrap(workspace.layout.tabID(showing: path), workspace.errorMessage ?? "")
        let session = try XCTUnwrap(workspace.document(for: tabID).markdownSession)
        let controller = try host(AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        func editor() -> MarkdownTextView? {
            descendants(of: controller.view, matching: MarkdownTextView.self).first { editor in editor.window != nil && editor.text == session.text }
        }
        try await waitUntil("the note's text view") { editor().map { editor in editor.bounds.width > 0 } == true }
        let shownEditor = try XCTUnwrap(editor())
        // As a tap in the text does: the text view refuses first responder without a touch.
        shownEditor.beginEditing()
        try await waitUntil("the note is written in") { shownEditor.isFirstResponder }
        return (shownEditor, session)
    }

    /// A board of two cards, shown in the workspace's panes.
    private func canvasBoard() async throws -> (CanvasSession, UIView, UIWindow) {
        let directory = hostedTemporaryLocation(named: "TouchUndoCanvas")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        locations.append(directory)
        let board = "{\n\t\"nodes\":[\n"
            + "\t\t{\"id\":\"4000000000000001\",\"type\":\"text\",\"text\":\"First\",\"x\":0,\"y\":0,\"width\":240,\"height\":120},\n"
            + "\t\t{\"id\":\"4000000000000002\",\"type\":\"text\",\"text\":\"Second\",\"x\":400,\"y\":0,\"width\":240,\"height\":120}\n"
            + "\t],\n\t\"edges\":[]\n}"
        try Data(board.utf8).write(to: directory.appendingPathComponent("Board.canvas"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathExtension("index").appendingPathComponent("index.sqlite"))
        locations.append(directory.appendingPathExtension("index"))
        _ = try await index.reconcile(root: directory)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        let path = try VaultPath("Board.canvas")
        await workspace.open(path)
        let tabID = try XCTUnwrap(workspace.layout.tabID(showing: path), workspace.errorMessage ?? "")
        let session = try XCTUnwrap(workspace.document(for: tabID).canvasSession)
        let controller = try host(AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        try await waitUntil("the board") { self.boardController(in: controller) != nil }
        let boardView = try XCTUnwrap(boardController(in: controller)?.view)
        try await waitUntil { session.viewSize.width > 0 }
        return (session, boardView, try XCTUnwrap(boardView.window))
    }

    private func boardController(in controller: UIViewController) -> CanvasBoardViewController? {
        if let boardController = controller as? CanvasBoardViewController { return boardController }
        for child in controller.children { if let found = boardController(in: child) { return found } }
        return nil
    }

    private func center(of node: CanvasNode, in session: CanvasSession) -> CGPoint {
        let frame = session.viewport.viewFrame(forBoardFrame: node.frame)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// Fingers landing together around a point of the window and lifting a moment later, still.
    /// The recognizer decides as the last lifts, within the event: an undo has happened when this returns.
    private func tap(fingers fingerCount: Int, around point: CGPoint, in window: UIWindow) async {
        let offsets: [CGFloat] = fingerCount == 1 ? [0] : (0..<fingerCount).map { fingerIndex in CGFloat(fingerIndex) * 60 - CGFloat(fingerCount - 1) * 30 }
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: offsets.map { offset in CGPoint(x: point.x + offset, y: point.y) })
        await touches.hold(seconds: 0.05)
        touches.end()
    }

    /// The taps installed on a pane's view.
    private func touchUndoTaps(on view: UIView) -> TouchUndoTapRecognizer? {
        view.gestureRecognizers?.lazy.compactMap { recognizer in recognizer as? TouchUndoTapRecognizer }.first
    }

    /// The taps read the setting from this test's own preferences.
    private func useOwnPreferences(on view: UIView) throws {
        let recognizer = try XCTUnwrap(touchUndoTaps(on: view), "Installed on the iPad.")
        let preferences = try XCTUnwrap(preferences)
        recognizer.isTurnedOn = { TouchUndoPreference.isOn(in: preferences, takesApplePencil: true) }
    }

    /// Waits until the page has stopped gliding from a scroll, and for as long after as fingers
    /// landing are taken to stop it, so the next touches are judged on their own.
    private func waitUntilStill(_ recognizer: TouchUndoTapRecognizer) async throws {
        try await waitUntil("the page is still") { !recognizer.isPageMoving() }
    }

    /// Until palm rejection's moment after the Pencil left is over: fingers landing before are the writing hand.
    private func waitUntilThePencilIsAway() async throws {
        try await waitUntil("the Pencil is away") { !PencilActivity.isActive(at: PencilActivity.now) }
    }

    /// Apple Pencil on the screen, as `PencilActivity` hears of it.
    private func putPencilDown() -> StandInTouch {
        let pencilFollower = PencilActivityRecognizer(target: nil, action: nil)
        let pencil = StandInTouch(type: .pencil, phase: .began, timestamp: PencilActivity.now)
        pencilFollower.touchesBegan([pencil], with: UIEvent())
        XCTAssertTrue(PencilActivity.isPencilTouching(at: PencilActivity.now))
        return pencil
    }

    private func liftPencil(_ pencil: StandInTouch) {
        pencil.standInPhase = .ended
        pencil.standInTimestamp = PencilActivity.now
        PencilActivity.forgetPencil()
    }

    private func assertStillDrawn(_ page: PDFPage, _ session: PDFSession, _ message: String, line: UInt = #line) {
        XCTAssertEqual(inkCount(on: page), 1, message, line: line)
        XCTAssertTrue(session.undoAvailability.canUndo, message, line: line)
    }

    /// Counts the steps an undo manager took back.
    private final class UndoneSteps { var count = 0 }

    private func firstResponder() -> UIResponder? {
        FirstResponderProbe.found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.touchUndoTestsReportFirstResponder(_:)), to: nil, from: nil, for: nil)
        return FirstResponderProbe.found
    }

    private func host(_ rootView: AnyView) throws -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: rootView)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        windows.append(window)
        return controller
    }

    private func visibleMiddle(of view: UIView) -> CGPoint {
        view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: view.window)
    }

    private var strokeCount = 0

    private func stroke(atHeight height: CGFloat, startingAt startX: CGFloat = 50) -> PKStroke {
        strokeCount += 1
        let creationDate = Date(timeIntervalSinceReferenceDate: Double(strokeCount))
        let points = (0...10).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: startX + CGFloat(pointIndex) * 10, y: height), timeOffset: Double(pointIndex) / 10,
                          size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: creationDate))
    }

    private func inkCount(on page: PDFPage) -> Int {
        page.annotations.filter { annotation in annotation.type == "Ink" }.count
    }

    private func attachScreenshot(of window: UIWindow, named name: String) {
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func descendants<View: UIView>(of parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in
            ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type)
        }
    }
}

/// The first responder, found by sending an action to no target: UIKit gives it to the first responder.
@MainActor
private enum FirstResponderProbe {
    static weak var found: UIResponder?
}

extension UIResponder {
    @objc fileprivate func touchUndoTestsReportFirstResponder(_ sender: Any?) {
        FirstResponderProbe.found = self
    }
}
#endif
