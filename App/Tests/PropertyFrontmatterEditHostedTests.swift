/**
 * File: PropertyFrontmatterEditHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Property changes made outside the note's text (the Properties panel, a cover, Add Property) reach the
 *              editor on screen while it does not have the keyboard: `---` stays three hyphens, the change is one undo
 *              step, and the editor stays where it is scrolled.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 30/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

@MainActor
final class PropertyFrontmatterEditHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testAPanelEditKeepsEveryTripleHyphenAndIsOneUndoStep() async throws {
        let original = "---\ntitle: Trip\n---\nDay one.\n\n---\n\nDay two -- by train.\n"
        let (session, editor) = try await openEditor(on: original)
        editor.resignFirstResponder()
        XCTAssertFalse(editor.isFirstResponder, "the panel's field has the keyboard, not the note")
        let scrollPlace = editor.contentOffset

        session.replaceProperties([NoteProperty(key: "title", value: .text("Lisbon")), NoteProperty(key: "tags", value: .list(["travel"]))])
        let expected = "---\ntitle: Lisbon\ntags:\n  - travel\n---\nDay one.\n\n---\n\nDay two -- by train.\n"
        try await waitUntil("the editor shows the new properties") { editor.text == expected }
        XCTAssertFalse(editor.text.contains("—"), "no hyphens were turned into dashes")
        XCTAssertEqual(session.text, expected)
        XCTAssertEqual(editor.contentOffset, scrollPlace)

        XCTAssertTrue(editor.undoManager?.canUndo == true)
        editor.undoManager?.undo()
        try await waitUntil("undo brings the old properties back") { session.text == original }
        XCTAssertFalse(editor.undoManager?.canUndo == true, "the change was one undo step")
    }

    /// Undo and Redo with the note's keyboard up put the cursor at the property, whose YAML then stood in place of the rows
    /// (Property-editing-todo.md section 7).
    func testUndoOfAPropertyWithTheKeyboardUpLeavesTheCursorInTheText() async throws {
        let original = "---\ntitle: Trip\nstatus: Draft\n---\nDay one.\n\nDay two.\n"
        let changed = original.replacingOccurrences(of: "status: Draft\n", with: "")
        for hasKeyboardDuringTheChange in [true, false] {
            let (session, editor) = try await openEditor(on: original)
            let place = (original as NSString).range(of: "two").location, placeWhenChanged = (changed as NSString).range(of: "two").location
            editor.beginEditing()
            XCTAssertTrue(editor.isFirstResponder)
            editor.selectedRange = NSRange(location: place, length: 0)
            try await waitUntil("the session has the cursor") { session.selection == editor.selectedRange }
            if !hasKeyboardDuringTheChange { editor.resignFirstResponder() }
            session.replaceProperties([NoteProperty(key: "title", value: .text("Trip"))])
            try await waitUntil("the property is gone") { editor.text == changed && session.text == changed }
            XCTAssertEqual(editor.selectedRange, NSRange(location: placeWhenChanged, length: 0))
            if !hasKeyboardDuringTheChange { editor.beginEditing() }

            for _ in 0..<2 {
                editor.undoManager?.undo()
                try await waitUntil("Undo brings it back") { session.text == original }
                XCTAssertEqual(editor.selectedRange, NSRange(location: place, length: 0), "after Undo")
                editor.undoManager?.redo()
                try await waitUntil("Redo takes it away") { session.text == changed }
                XCTAssertEqual(editor.selectedRange, NSRange(location: placeWhenChanged, length: 0), "after Redo")
            }
        }
    }

    func testAddDetailsMakesAnEmptyFrontmatterWithItsHyphensIntact() async throws {
        let (session, editor) = try await openEditor(on: "Body.\n")
        editor.resignFirstResponder()
        session.beginAddingPropertyInPanel()
        try await waitUntil("the editor shows the new frontmatter") { editor.text == "---\n---\nBody.\n" }
        XCTAssertEqual(session.text, "---\n---\nBody.\n")
        try session.setCover(try VaultPath("Attachments/Beach.png"))
        try await waitUntil("the cover is written") { editor.text == "---\nbanner: \"[[Attachments/Beach.png]]\"\n---\nBody.\n" }
        XCTAssertFalse(editor.text.contains("—"))
    }

    /// A note that fits on the screen, with the cursor at its end, stays at its top as Add Property makes its frontmatter
    /// and as the cursor is put on the last line again; one longer than the screen still scrolls to a cursor put at its end
    /// (HUNT-1911).
    func testAddPropertyLeavesAShortNoteAtItsTopWithTheCursorAtItsEnd() async throws {
        let noteText = "# Shopping\n\nFlour, eggs and blueberries.\n\n#recipe\n"
        let (session, editor) = try await openEditor(on: noteText)
        editor.beginEditing()
        XCTAssertTrue(editor.isFirstResponder)
        editor.selectedRange = NSRange(location: (noteText as NSString).length - 1, length: 0)
        try await waitUntil("the session has the cursor") { session.selection == editor.selectedRange }
        editor.resignFirstResponder()
        let top = -editor.adjustedContentInset.top
        editor.setContentOffset(CGPoint(x: 0, y: top), animated: false)

        session.beginAddingPropertyInPanel()
        try await waitUntil("the editor shows the new frontmatter") { editor.text == "---\n---\n" + noteText && session.selectionRequest == nil }
        XCTAssertEqual(editor.selectedRange.location, (editor.text as NSString).length - 1, "the cursor stays at the end")
        XCTAssertEqual(editor.contentOffset.y, -editor.adjustedContentInset.top, accuracy: 0.5, "the note's start stays below the bar")
    }

    /// The system scrolls to the last line together with the room kept below the text, as a tap on that line brings the
    /// keyboard: a note that fits stays where it is on the iPhone and the iPad (HUNT-1911).
    func testTheSystemsScrollToTheLastLineLeavesAShortNoteAtItsTop() async throws {
        let noteText = "# Breakfast\n\nSunday, for two.\n\nWith blueberries on top.\n"
        let (_, editor) = try await openEditor(on: noteText)
        let top = -editor.adjustedContentInset.top
        editor.setContentOffset(CGPoint(x: 0, y: top), animated: false)
        let end = try XCTUnwrap(editor.position(from: editor.beginningOfDocument, offset: (noteText as NSString).length - 1))
        let caret = editor.caretRect(for: end)
        editor.scrollRectToVisible(CGRect(x: caret.minX, y: caret.minY, width: caret.width, height: editor.contentSize.height - caret.minY), animated: false)
        XCTAssertEqual(editor.contentOffset.y, top, accuracy: 0.5)
    }

    func testACursorPutOutOfSightIsScrolledTo() async throws {
        let noteText = (1...120).map { number in "Paragraph \(number).\n\n" }.joined()
        let (session, editor) = try await openEditor(on: noteText)
        let top = editor.contentOffset.y
        session.requestSelection(NSRange(location: (noteText as NSString).length - 2, length: 0))
        try await waitUntil("the cursor is put") { session.selectionRequest == nil }
        try await waitUntil("the note scrolls to it") { editor.contentOffset.y > top + editor.bounds.height }
    }

    // MARK: Helpers

    private func openEditor(on noteText: String) async throws -> (MarkdownSession, MarkdownTextView) {
        let directory = try TemporaryVault.make(prefix: "PropertyFrontmatterEdit", files: ["Trip.md": noteText], for: self).root
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        try await waitUntil("the note's editor is on screen") { self.editors(in: controller.view).contains { editor in editor.text == noteText } }
        let editor = try XCTUnwrap(editors(in: controller.view).first { editor in editor.text == noteText })
        return (session, editor)
    }

    private func editors(in view: UIView) -> [MarkdownTextView] {
        view.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + editors(in: child) }.filter { editor in editor.window != nil }
    }
}
#endif
