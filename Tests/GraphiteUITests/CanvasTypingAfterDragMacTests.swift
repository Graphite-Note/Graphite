/**
 * File: CanvasTypingAfterDragMacTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: On the Mac, a drag on a canvas that ends the typing in a card or in a group's name leaves nothing of that
 *              field behind: the next double click brings a field with the keyboard, on the same card or group too.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class CanvasTypingAfterDragMacTests: XCTestCase {
    private var pressNumber = 0

    /// A board with a text card and, under it, a group, 100 points from the left of a window nobody sees.
    private func showBoard() async throws -> (CanvasSession, NSWindow) {
        let json = "{\"nodes\":[{\"id\":\"group\",\"type\":\"group\",\"x\":0,\"y\":200,\"width\":200,\"height\":100,\"label\":\"Week\"},"
            + "{\"id\":\"card\",\"type\":\"text\",\"x\":0,\"y\":0,\"width\":200,\"height\":100,\"text\":\"One\"}],\"edges\":[]}"
        let vault = try TemporaryVault.make(prefix: "CanvasTypingAfterDrag", for: self)
        let canvasPath = try VaultPath("Board.canvas")
        try vault.writeFile(canvasPath.rawValue, text: json)
        let store = VaultStore(root: vault.root)
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: try IsolatedDeviceState.make(prefix: "CanvasTypingAfterDrag", for: self).preferences) { _ in }
        let environment = CanvasCardEnvironment(
            canvasPath: canvasPath, root: vault.root, index: try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite")),
            configuration: ReadingConfiguration(), renderCache: CanvasCardRenderCache(), follow: { _, _, _ in }, open: { _ in }, openPDF: { _, _ in },
            baseContext: nil, imageActions: nil)
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.claimsKeyboard = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: CanvasBoardHost(session: session, environment: environment)
            .overlay { CanvasLabelField(session: session) }.frame(width: 600, height: 500))
        window.showInvisibly()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in
            window.close()
            NSApp.discardEvents(matching: .any, before: nil)
        }
        session.isWriting = true
        // The board opens fitted to its view; from here a board point is a view point.
        try await waitUntil("the board has its size") { session.viewSize.width == 600 }
        session.setViewport(CanvasViewport(scale: 1, origin: CGPoint(x: -100, y: -100)), animated: false)
        try await waitUntil("the card shows its text") { session.detailedNodes.contains { node in node.id == "card" } }
        return (session, window)
    }

    /// SwiftUI's gestures take the mouse only from the application's own event queue. `point` is from the window's top left.
    private func send(_ type: NSEvent.EventType, at point: CGPoint, clickCount: Int = 1, in window: NSWindow) throws {
        if type == .leftMouseDown { pressNumber += 1 }
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: point.x, y: 500 - point.y), modifierFlags: [],
                                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                     eventNumber: pressNumber, clickCount: clickCount, pressure: 1))
        NSApp.postEvent(event, atStart: false)
        while let next = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) { NSApp.sendEvent(next) }
    }

    private func doubleClick(at point: CGPoint, in window: NSWindow) throws {
        for clickCount in 1...2 {
            try send(.leftMouseDown, at: point, clickCount: clickCount, in: window)
            try send(.leftMouseUp, at: point, clickCount: clickCount, in: window)
        }
    }

    /// A selection rectangle drawn on the empty board, beside the card and the group.
    private func dragOnEmptyBoard(in window: NSWindow) throws {
        try send(.leftMouseDown, at: CGPoint(x: 400, y: 450), in: window)
        for step in 1...4 { try send(.leftMouseDragged, at: CGPoint(x: 400 + step * 20, y: 460), in: window) }
        try send(.leftMouseUp, at: CGPoint(x: 480, y: 460), in: window)
    }

    private func typedInView(in window: NSWindow, isName: Bool) -> NSTextView? {
        guard let textView = window.firstResponder as? NSTextView, textView.isFieldEditor == isName else { return nil }
        return textView
    }

    /// The letters went nowhere, and Delete deleted the card, which was the selection.
    func testACardTypedInAgainAfterADragHasTheKeyboard() async throws {
        let (session, window) = try await showBoard()
        for time in ["first", "second", "third"] {
            try doubleClick(at: CGPoint(x: 200, y: 150), in: window)
            try await waitUntil("the card's text has the keyboard the \(time) time") { self.typedInView(in: window, isName: false) != nil }
            XCTAssertEqual(session.textEdit?.nodeIdentifier, "card")
            try dragOnEmptyBoard(in: window)
            try await waitUntil("the board has the keyboard after the \(time) drag") { window.firstResponder is CanvasBoardMacKeyNSView }
            XCTAssertNil(session.textEdit)
        }
    }

    /// The field that was going ended the new naming as well, so the double click seemed to do nothing.
    func testAGroupNamedAgainAfterADragHasItsField() async throws {
        let (session, window) = try await showBoard()
        for time in ["first", "second", "third"] {
            try doubleClick(at: CGPoint(x: 101, y: 350), in: window)
            try await waitUntil("the group's name has the keyboard the \(time) time") { self.typedInView(in: window, isName: true)?.string == "Week" }
            XCTAssertEqual(session.nameRequest, .groupLabel(nodeIdentifier: "group"))
            try dragOnEmptyBoard(in: window)
            try await waitUntil("the board has the keyboard after the \(time) drag") { window.firstResponder is CanvasBoardMacKeyNSView }
            XCTAssertNil(session.nameRequest)
        }
    }
}
#endif
