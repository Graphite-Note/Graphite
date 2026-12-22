/**
 * File: RenameInPlaceMacTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A bookmark is renamed in its row of the Bookmarks view and a canvas group's name on the board, where they
 *              are shown, with no alert: the field takes the keyboard with the old name, Return saves the new one, Escape
 *              keeps the old one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class RenameInPlaceMacTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
        testBed.tearDown()
    }

    private func show(_ view: some View, size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.showInvisibly()
        windows.append(window)
        return window
    }

    /// The field editor once a field shown in `window` has the keyboard holding `text`. The window's field editor stays
    /// first responder for a moment after its field is gone, with the field's last text.
    private func fieldEditor(in window: NSWindow, holding text: String) async throws -> NSTextView {
        func shownEditor() -> NSTextView? {
            guard let editor = window.firstResponder as? NSTextView, let field = editor.delegate as? NSTextField,
                  field.window === window, field.superview != nil, editor.string == text else { return nil }
            return editor
        }
        try await waitUntil("a shown field takes the keyboard with “\(text)”") { shownEditor() != nil }
        return try XCTUnwrap(shownEditor())
    }

    private func press(_ characters: String, keyCode: UInt16, in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                                   isARepeat: false, keyCode: keyCode))
        window.sendEvent(event)
    }

    func testABookmarkIsRenamedInItsRow() async throws {
        let bookmarksJSON = "{\"items\":[{\"type\":\"file\",\"path\":\"Welcome.md\",\"title\":\"Start here\"}]}"
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Welcome.md": "Text.", ".obsidian/bookmarks.json": bookmarksJSON])
        await workspace.reloadBookmarks()
        let overview = VaultOverviewModel()
        let window = show(List { VaultBookmarksList(workspace: workspace, overview: overview) }, size: CGSize(width: 300, height: 300))
        let bookmark = try XCTUnwrap(workspace.bookmarks.items.first)

        overview.renamedBookmark = bookmark // Rename… in the row's menu.
        let editor = try await fieldEditor(in: window, holding: "Start here")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 10), "The name is selected, as a renamed file's is.")
        editor.insertText("Begin", replacementRange: editor.selectedRange())
        try press("\r", keyCode: 36, in: window)

        try await waitUntil("the bookmark is renamed") { workspace.bookmarks.items.first?.title == "Begin" }
        XCTAssertNil(overview.renamedBookmark, "The row shows its name again.")
        let saved = try String(contentsOf: vault.appendingPathComponent(".obsidian/bookmarks.json"), encoding: .utf8)
        XCTAssertTrue(saved.contains("\"Begin\""), saved)
    }

    func testACanvasGroupIsNamedOnTheBoardAndEscapeKeepsItsName() async throws {
        let board = "{\"nodes\":[{\"id\":\"9000000000000001\",\"type\":\"group\",\"x\":0,\"y\":100,\"width\":400,\"height\":300,\"label\":\"Topic\"}],\"edges\":[]}"
        let vault = try TemporaryVault.make(prefix: "RenameInPlace", for: self).root
        defer { try? FileManager.default.removeItem(at: vault) }
        let canvasPath = try VaultPath("Board.canvas")
        try Data(board.utf8).write(to: vault.appendingPathComponent(canvasPath.rawValue))
        let store = VaultStore(root: vault)
        let deviceDefaults = try IsolatedDeviceState.make(prefix: "RenameInPlaceMacTests", for: self).preferences
        let session = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: ManualClock(),
                                        deviceDefaults: deviceDefaults) { _ in }
        session.viewSize = CGSize(width: 600, height: 500)
        session.isWriting = true
        let window = show(CanvasLabelField(session: session).frame(width: 600, height: 500), size: CGSize(width: 600, height: 500))

        session.nameRequest = .groupLabel(nodeIdentifier: "9000000000000001")
        var editor = try await fieldEditor(in: window, holding: "Topic")
        editor.insertText("Lecture 3", replacementRange: editor.selectedRange())
        try press("\r", keyCode: 36, in: window)
        try await waitUntil("the group is named") {
            if case .group(let label, _, _)? = session.file.node(withIdentifier: "9000000000000001")?.content { return label == "Lecture 3" }
            return false
        }
        XCTAssertNil(session.nameRequest, "The field is gone.")
        try await waitUntil("the field leaves the window") { (window.firstResponder as? NSTextView).map { editor in (editor.delegate as? NSView)?.superview == nil } ?? true }

        session.nameRequest = .groupLabel(nodeIdentifier: "9000000000000001")
        editor = try await fieldEditor(in: window, holding: "Lecture 3")
        editor.insertText("Other", replacementRange: editor.selectedRange())
        try press("\u{1B}", keyCode: 53, in: window)
        try await waitUntil("Escape ends the field") { session.nameRequest == nil }
        try await waitUntil("the field leaves the window") { (window.firstResponder as? NSTextView).map { editor in (editor.delegate as? NSView)?.superview == nil } ?? true }
        if case .group(let label, _, _)? = session.file.node(withIdentifier: "9000000000000001")?.content {
            XCTAssertEqual(label, "Lecture 3", "Escape keeps the name.")
        }

        session.nameRequest = .groupLabel(nodeIdentifier: "9000000000000001")
        editor = try await fieldEditor(in: window, holding: "Lecture 3")
        editor.insertText("Lecture 4", replacementRange: editor.selectedRange())
        try await waitUntil("the name typed reaches the board") { session.typedName == "Lecture 4" }
        session.isWriting = false // The Write button or ⌘E, with the field still open (HUNT-690).
        XCTAssertNil(session.nameRequest, "The field goes with Write.")
        if case .group(let label, _, _)? = session.file.node(withIdentifier: "9000000000000001")?.content {
            XCTAssertEqual(label, "Lecture 4", "The name typed is kept, as a card's text is.")
        }
    }
}
#endif
