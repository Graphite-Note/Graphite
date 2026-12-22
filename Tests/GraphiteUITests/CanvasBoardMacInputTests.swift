/**
 * File: CanvasBoardMacInputTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The canvas board on the Mac: what a scroll does over the board and over a card, the keys and Edit menu
 *              items of an arranged board (Select All, Delete, Undo, Redo, Escape) acting on the board's own history, and
 *              the keyboard coming back to the board when a field on it closes.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

final class CanvasBoardScrollTests: XCTestCase {
    func testATrackpadMovesTheBoardWithTheFingersAndAWheelALineANotch() {
        XCTAssertEqual(CanvasBoardScroll.panTranslation(deltaX: 3, deltaY: -5, hasPreciseDeltas: true), CGSize(width: 3, height: -5))
        XCTAssertEqual(CanvasBoardScroll.panTranslation(deltaX: 0, deltaY: 1, hasPreciseDeltas: false), CGSize(width: 0, height: CanvasBoardScroll.pointsPerLine))
    }

    func testACommandScrollUpEnlargesAndDownShrinks() {
        XCTAssertGreaterThan(CanvasBoardScroll.zoomFactor(deltaY: 10, hasPreciseDeltas: true), 1)
        XCTAssertLessThan(CanvasBoardScroll.zoomFactor(deltaY: -10, hasPreciseDeltas: true), 1)
        XCTAssertEqual(CanvasBoardScroll.zoomFactor(deltaY: 0, hasPreciseDeltas: false), 1)
    }

    func testACardReadScrollsItselfAndACardArrangedLeavesTheScrollToTheBoard() {
        XCTAssertTrue(CanvasBoardScroll.boardTakesScroll(isWriting: false, isOverCard: false, isOverEditedCard: false))
        XCTAssertFalse(CanvasBoardScroll.boardTakesScroll(isWriting: false, isOverCard: true, isOverEditedCard: false))
        XCTAssertTrue(CanvasBoardScroll.boardTakesScroll(isWriting: true, isOverCard: true, isOverEditedCard: false))
        XCTAssertFalse(CanvasBoardScroll.boardTakesScroll(isWriting: true, isOverCard: true, isOverEditedCard: true), "The text typed scrolls.")
    }
}

#if os(macOS)
import AppKit
import SwiftUI

@MainActor
final class CanvasBoardMacKeysTests: XCTestCase {
    private var vault: URL?
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.close()
        window = nil
        if let vault { try? FileManager.default.removeItem(at: vault) }
    }

    /// A board of two text cards, side by side, and a picture's card under the first, shown in a window with the board's key view.
    private func board(clock: ManualClock = ManualClock()) async throws -> (CanvasSession, CanvasBoardMacKeyNSView) {
        let json = "{\"nodes\":[{\"id\":\"9000000000000001\",\"type\":\"text\",\"x\":0,\"y\":0,\"width\":200,\"height\":100,\"text\":\"One\"},"
            + "{\"id\":\"9000000000000002\",\"type\":\"text\",\"x\":300,\"y\":0,\"width\":200,\"height\":100,\"text\":\"Two\"},"
            + "{\"id\":\"9000000000000003\",\"type\":\"file\",\"x\":0,\"y\":200,\"width\":200,\"height\":100,\"file\":\"Chart.png\"}],\"edges\":[]}"
        let root = try TemporaryVault.make(prefix: "CanvasBoardMacKeys", for: self).root
        vault = root
        let canvasPath = try VaultPath("Board.canvas")
        try Data(json.utf8).write(to: root.appendingPathComponent(canvasPath.rawValue))
        let store = VaultStore(root: root)
        let deviceDefaults = try IsolatedDeviceState.make(prefix: "CanvasBoardMacKeysTests", for: self).preferences
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: clock,
                                        deviceDefaults: deviceDefaults) { _ in }
        session.viewSize = CGSize(width: 800, height: 600)
        session.viewport = CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100))
        let keyView = CanvasBoardMacKeyNSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        keyView.session = session
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = keyView
        self.window = window
        return (session, keyView)
    }

    private func validates(_ action: Selector, in view: NSView) -> Bool {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        return (view as? NSUserInterfaceValidations)?.validateUserInterfaceItem(item) ?? false
    }

    func testTheBoardTakesTheKeyboardOnlyInWrite() async throws {
        let (session, keyView) = try await board()
        XCTAssertFalse(keyView.acceptsFirstResponder, "Reading, Delete and ⌘A belong to the window.")
        session.isWriting = true
        XCTAssertTrue(keyView.acceptsFirstResponder)
        XCTAssertTrue(keyView.undoManager === session.undoManager, "Edit › Undo reaches the board's own history.")
    }

    func testSelectAllDeleteUndoAndRedoActOnTheBoard() async throws {
        let (session, keyView) = try await board()
        session.isWriting = true
        XCTAssertFalse(validates(#selector(CanvasBoardMacKeyNSView.undo(_:)), in: keyView), "Nothing to undo yet.")
        XCTAssertFalse(validates(#selector(CanvasBoardMacKeyNSView.delete(_:)), in: keyView), "Nothing selected.")

        keyView.selectAll(nil)
        XCTAssertEqual(session.selectedNodeIdentifiers.count, 3)
        keyView.deleteBackward(nil)
        XCTAssertTrue(session.file.nodes.isEmpty, "Delete removes the selection.")
        XCTAssertTrue(validates(#selector(CanvasBoardMacKeyNSView.undo(_:)), in: keyView))

        keyView.undo(nil)
        XCTAssertEqual(session.file.nodes.count, 3, "⌘Z brings the cards back.")
        keyView.redo(nil)
        XCTAssertTrue(session.file.nodes.isEmpty, "⇧⌘Z removes them again.")
    }

    func testAClosedFieldGivesTheKeyboardBackToTheBoardUnlessAFieldElsewhereTookIt() async throws {
        let (session, keyView) = try await board()
        let window = try XCTUnwrap(keyView.window)
        let searchField = NSTextField(frame: CGRect(x: 0, y: 560, width: 200, height: 24))
        keyView.addSubview(searchField)
        let keys = CanvasBoardMacKeys()
        keys.view = keyView
        session.isWriting = true

        // A label named on the board: its field gave the keyboard back to the window.
        window.makeFirstResponder(nil)
        keys.claimIfNobodyHasIt()
        XCTAssertTrue(window.firstResponder === keyView, "⌘Z and Delete reach the board again.")

        // The naming ended because the search field was clicked: the search keeps the keyboard.
        window.makeFirstResponder(searchField)
        let searchEditor = window.firstResponder
        keys.claimIfNobodyHasIt()
        XCTAssertTrue(window.firstResponder === searchEditor)
    }

    // MARK: Clicks

    private func click(_ clickNumber: Int, onBoardPoint boardPoint: CGPoint, with clicks: CanvasBoardMacClicks, in session: CanvasSession,
                       modifiers: NSEvent.ModifierFlags = []) {
        clicks.take(clickNumber: clickNumber, at: session.viewport.viewPoint(forBoardPoint: boardPoint), modifiers: modifiers, in: session) {}
    }

    func testAClickSelectsACardAtOnceAndASecondOneEditsIt() async throws {
        let clock = ManualClock()
        let (session, _) = try await board(clock: clock)
        let clicks = CanvasBoardMacClicks()
        session.isWriting = true
        let firstCard = CGPoint(x: 100, y: 50), secondCard = CGPoint(x: 400, y: 50)

        click(1, onBoardPoint: firstCard, with: clicks, in: session)
        XCTAssertEqual(session.selectedNodeIdentifiers, ["9000000000000001"], "Selected as it is clicked, before a double click is ruled out.")
        click(1, onBoardPoint: secondCard, with: clicks, in: session, modifiers: .shift)
        XCTAssertEqual(session.selectedNodeIdentifiers, ["9000000000000001", "9000000000000002"])

        click(1, onBoardPoint: secondCard, with: clicks, in: session)
        XCTAssertNil(session.textEdit)
        click(2, onBoardPoint: secondCard, with: clicks, in: session)
        XCTAssertEqual(session.textEdit?.nodeIdentifier, "9000000000000002", "The double click edits the card its first click selected.")
        XCTAssertEqual(clock.pendingSleepCount, 0)
    }

    func testOnlyAClickOnTheSelectedPictureWaitsForADoubleClick() async throws {
        let clock = ManualClock()
        let (session, _) = try await board(clock: clock)
        let clicks = CanvasBoardMacClicks()
        session.isWriting = true
        let pictureCard = CGPoint(x: 100, y: 250)

        click(1, onBoardPoint: pictureCard, with: clicks, in: session)
        XCTAssertEqual(session.selectedNodeIdentifiers, ["9000000000000003"])
        XCTAssertNil(session.pictureZoomRequest)

        click(1, onBoardPoint: pictureCard, with: clicks, in: session)
        try await waitUntil("the click waits for a second one") { clock.pendingSleepCount == 1 }
        XCTAssertNil(session.pictureZoomRequest)
        click(2, onBoardPoint: pictureCard, with: clicks, in: session)
        try await waitUntil("the double click takes its place") { clock.pendingSleepCount == 0 }
        XCTAssertNil(session.pictureZoomRequest, "A double click zooms the board to the card and opens no picture over it.")

        click(1, onBoardPoint: pictureCard, with: clicks, in: session)
        try await waitUntil("the click waits for a second one") { clock.pendingSleepCount == 1 }
        clock.advance(by: .seconds(NSEvent.doubleClickInterval))
        try await waitUntil("the picture opens") { session.pictureZoomRequest != nil }
    }

    func testEscapeClearsTheSelection() async throws {
        let (session, keyView) = try await board()
        session.isWriting = true
        keyView.selectAll(nil)
        keyView.cancelOperation(nil)
        XCTAssertFalse(session.hasSelection)
    }

    func testAScrollPansTheBoardExceptOverACardThatIsRead() async throws {
        let (session, keyView) = try await board()
        let start = session.viewport
        let overEmptyBoard = session.viewport.viewPoint(forBoardPoint: CGPoint(x: 250, y: 300))
        XCTAssertTrue(keyView.scroll(at: overEmptyBoard, deltaX: 0, deltaY: -40, hasPreciseDeltas: true, zooms: false))
        XCTAssertEqual(session.viewport.viewPoint(forBoardPoint: .zero).y, start.viewPoint(forBoardPoint: .zero).y - 40, accuracy: 0.5,
                       "The board follows the fingers up.")

        let overCard = session.viewport.viewPoint(forBoardPoint: CGPoint(x: 100, y: 50))
        XCTAssertFalse(keyView.scroll(at: overCard, deltaX: 0, deltaY: -40, hasPreciseDeltas: true, zooms: false), "A card read scrolls its note.")
        session.isWriting = true
        XCTAssertTrue(keyView.scroll(at: overCard, deltaX: 0, deltaY: -40, hasPreciseDeltas: true, zooms: false), "Arranged, the board scrolls.")

        let scale = session.viewport.scale
        XCTAssertTrue(keyView.scroll(at: overEmptyBoard, deltaX: 0, deltaY: 30, hasPreciseDeltas: true, zooms: true))
        XCTAssertGreaterThan(session.viewport.scale, scale, "⌘-scrolling up zooms in.")
    }

    /// Reading a board, a scroll over a picture or a web link did nothing: the board left it to a card that has nothing to scroll (HUNT-473).
    func testAScrollOverAPictureOrALinkMovesTheBoardRead() async throws {
        let frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        func scrolls(_ content: CanvasNode.Content) -> Bool {
            CanvasCardContentScrolling.scrolls(CanvasNode(id: "1", content: content, frame: frame))
        }
        XCTAssertTrue(scrolls(.text("One")))
        XCTAssertTrue(scrolls(.file(path: "Folder/Note.md", subpath: nil)))
        XCTAssertTrue(scrolls(.file(path: "Books.base", subpath: nil)))
        XCTAssertFalse(scrolls(.file(path: "Photo.png", subpath: nil)))
        XCTAssertFalse(scrolls(.file(path: "Slides.pdf", subpath: nil)))
        XCTAssertFalse(scrolls(.link(address: "https://example.com")))
    }

    /// The command palette over a canvas did not scroll: the board behind it took every scroll of the window (HUNT-472).
    func testAScrollOverAPaletteLeavesTheBoardWhereItIs() async throws {
        let (session, keyView) = try await board()
        let window = try XCTUnwrap(keyView.window)
        let palette = NSHostingView(rootView: Color.clear.keepsScrollsFromViewsBehind())
        palette.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        keyView.addSubview(palette)
        window.layoutIfNeeded()
        let start = session.viewport

        XCTAssertFalse(keyView.takeScroll(scrollEvent(atWindowPoint: CGPoint(x: 200, y: 300), in: window)), "The palette's list scrolls.")
        XCTAssertEqual(session.viewport, start)
        XCTAssertTrue(keyView.takeScroll(scrollEvent(atWindowPoint: CGPoint(x: 700, y: 100), in: window)), "Beside it the board scrolls.")

        palette.removeFromSuperview()
        XCTAssertTrue(keyView.takeScroll(scrollEvent(atWindowPoint: CGPoint(x: 200, y: 100), in: window)), "The palette closed.")
    }

    private func scrollEvent(atWindowPoint point: CGPoint, in window: NSWindow) -> NSEvent {
        WindowScrollEvent(windowPoint: point, scrolledWindow: window)
    }
}

/// A trackpad scroll that says which window it is in: one made from a Core Graphics event has none.
private final class WindowScrollEvent: NSEvent {
    private var windowPoint = CGPoint.zero
    private weak var scrolledWindow: NSWindow?

    convenience init(windowPoint: CGPoint, scrolledWindow: NSWindow) {
        self.init()
        self.windowPoint = windowPoint
        self.scrolledWindow = scrolledWindow
    }

    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { scrolledWindow }
    override var locationInWindow: NSPoint { windowPoint }
    override var scrollingDeltaX: CGFloat { 0 }
    override var scrollingDeltaY: CGFloat { -40 }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
}
#endif
