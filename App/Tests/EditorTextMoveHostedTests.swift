/**
 * File: EditorTextMoveHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Text dragged within a note on the iPad and dropped back into it moves to the place it was let go as
 *              one step of the note's history (HUNT-377), beside a table or diagram it is dropped on (HUNT-521), in the
 *              hosted workspace.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// Text dragged within a note and dropped back into it (HUNT-377). The drag itself is UIKit's
/// and is not synthesized: the test notes the dragged text as the drag delegate does, the place
/// it was let go as the drop delegate does, and moves it as the paste delegate does when UIKit
/// hands it the drop's item.
@MainActor
final class EditorTextMoveHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testTextDroppedWithinTheNoteMovesAsOneStepThatUndoAndRedoFollow() async throws {
        let original = "## Second law\n\n- Heat flows from hot to cold.\n"
        let (session, editor, coordinator) = try await openEditor(noteText: original)
        let dragged = (original as NSString).range(of: "Second ")

        coordinator.recordTextDraggedWithinNote(dragged, in: editor)
        coordinator.textDraggedWithinNote?.dropLocation = (original as NSString).length
        XCTAssertTrue(coordinator.moveTextDraggedWithinNote(to: (original as NSString).length, in: editor))

        let moved = "## law\n\n- Heat flows from hot to cold.\nSecond "
        try await waitUntil { session.text == moved }
        XCTAssertEqual(editor.text, moved, "The text is moved once, not inserted again beside the original.")
        XCTAssertEqual((editor.text as NSString).substring(with: editor.selectedRange), "Second ", "The moved text is selected at its new place.")
        XCTAssertNil(coordinator.textDraggedWithinNote)
        try await waitUntil("the move is a step of the history") { editor.undoManager?.canUndo == true }

        editor.undoManager?.undo()
        try await waitUntil { session.text == original }
        XCTAssertEqual(editor.text, original, "One undo puts the text back where it was.")
        editor.undoManager?.redo()
        try await waitUntil { session.text == moved }
    }

    func testAListItemDraggedUpItsListIsCountedAgainAndTakesNoOtherItem() async throws {
        let original = "1. one\n2. two\n3. three\n4. four\n\nEnd"
        let (_, editor, coordinator) = try await openEditor(noteText: original)
        coordinator.recordTextDraggedWithinNote((original as NSString).range(of: "4. four\n"), in: editor)
        coordinator.noteDrop(at: (original as NSString).range(of: "2. two").location, isOwnText: true, in: editor)
        let item = DroppedTextItem(NSItemProvider(object: "4. four\n" as NSString))
        coordinator.textPasteConfigurationSupporting(editor, transform: item)
        XCTAssertEqual(item.result, .noResult, "UIKit inserts no copy.")
        XCTAssertEqual(editor.text, "1. one\n2. four\n3. two\n4. three\n\nEnd")
        editor.undoManager?.undo()
        XCTAssertEqual(editor.text, original, "One undo puts the list back.")
    }

    func testNothingMovesWhenTheNoteChangedUnderTheDrag() async throws {
        let original = "Alpha beta gamma.\n"
        let (session, editor, coordinator) = try await openEditor(noteText: original)

        // The note changed under the drag: the text is no longer where it was, so nothing is
        // moved and the drop is left to UIKit, which inserts the dropped text as a copy.
        coordinator.recordTextDraggedWithinNote((original as NSString).range(of: "beta"), in: editor)
        coordinator.textDraggedWithinNote?.dropLocation = 0
        editor.selectedRange = NSRange(location: 0, length: 0)
        editor.insertText("X")
        try await waitUntil { session.text == "XAlpha beta gamma.\n" }
        XCTAssertFalse(coordinator.moveTextDraggedWithinNote(to: 0, in: editor))
        XCTAssertEqual(session.text, "XAlpha beta gamma.\n")
        XCTAssertNil(coordinator.textDraggedWithinNote, "The drag is forgotten either way.")

        // A drop that is not the note's own drag moves nothing.
        XCTAssertFalse(coordinator.moveTextDraggedWithinNote(to: 0, in: editor))
    }

    /// The window typed in is the one plugins act on. Text the note takes from another window or from its file is no typing here:
    /// with the note open in two windows, each key made the plugins change windows (HUNT-942).
    func testOnlyTextTypedInThisEditorCountsAsTyping() async throws {
        let (session, editor, coordinator) = try await openEditor(noteText: "Alpha\n")
        let typed = TypedChanges()
        coordinator.actions.textDidChange = { typed.count += 1 }
        session.text = "Alpha beta\n"
        session.showTextFromElsewhere?()
        XCTAssertEqual(editor.text, "Alpha beta\n")
        XCTAssertEqual(typed.count, 0)

        // Only the editor with the keyboard counts, which it takes after a touch or when editing is asked for.
        editor.beginEditing()
        XCTAssertTrue(editor.isFirstResponder)
        // A SwiftUI update gives the coordinator the pane's own actions again, and one can run while the letter goes in
        // (the text and the keyboard just changed). Such a try says nothing about typing, so the letter is typed again.
        var isCountingStill = false
        for _ in 0..<20 where !isCountingStill {
            window?.layoutIfNeeded() // An update that waits runs now.
            typed.count = 0
            coordinator.actions.textDidChange = { typed.count += 1 }
            editor.insertText("x")
            let countedWhileTyping = typed.count
            coordinator.actions.textDidChange?()
            isCountingStill = typed.count > countedWhileTyping
            if isCountingStill { XCTAssertGreaterThan(countedWhileTyping, 0, "The test's action was in place for the whole letter.") }
            await Task.yield()
        }
        XCTAssertTrue(isCountingStill, "SwiftUI replaced the test's action during each of 20 letters.")
    }

    @MainActor private final class TypedChanges {
        var count = 0
    }

    /// A drawn block's source is hidden under its view, so a drop on it lands on one of the source's characters: the
    /// text went there, which split the table or cut the diagram's closing fence from its line.
    func testTextDroppedOnADrawnBlockMovesBelowItOnLinesOfItsOwn() async throws {
        for block in ["| a | b |\n| --- | --- |\n| 1 | 2 |", "```mermaid\ngraph TD\nA --> B\n```"] {
            let original = "Heat flows from hot to cold.\n\n\(block)\n\nAfter.\n"
            let (session, editor, coordinator) = try await openEditor(noteText: original, viewMode: .livePreview)
            let blockRange = (original as NSString).range(of: block)
            try await waitUntil("the block is drawn") { coordinator.concealedEntries(in: editor).contains { entry in entry.range.location == blockRange.location } }
            for location in [blockRange.location + 3, NSMaxRange(blockRange) - 2] {
                coordinator.recordTextDraggedWithinNote((original as NSString).range(of: "Heat "), in: editor)
                coordinator.noteDrop(at: location, isOwnText: true, in: editor)
                let item = DroppedTextItem(NSItemProvider(object: "Heat " as NSString))
                coordinator.textPasteConfigurationSupporting(editor, transform: item)

                XCTAssertEqual(item.result, .noResult, "UIKit inserts no copy.")
                XCTAssertEqual(editor.text, "flows from hot to cold.\n\n\(block)\n\nHeat \n\nAfter.\n")
                editor.undoManager?.undo()
                XCTAssertEqual(editor.text, original, "One undo puts the text back.")
                try await waitUntil("the note follows, its block drawn again") {
                    session.text == original
                        && coordinator.concealedEntries(in: editor).contains { entry in entry.range.location == blockRange.location }
                }
            }
        }
    }

    /// A character typed there starts a paragraph below an empty line; a pasted or dropped one became a row of the table.
    func testACharacterPastedRightBelowATableStaysOutOfIt() async throws {
        let table = "| a |\n| --- |\n| 1 |"
        let (_, editor, _) = try await openEditor(noteText: table + "\n")
        editor.selectedRange = NSRange(location: editor.textStorage.length, length: 0)
        editor.insertPastedText("x")
        XCTAssertEqual(editor.text, table + "\n\nx")
        editor.insertPastedText("(")
        XCTAssertEqual(editor.text, table + "\n\nx(", "Anywhere else it goes in as it is.")
    }

    // MARK: Hosting

    private func openEditor(noteText: String, viewMode: NoteViewMode = .source) async throws -> (MarkdownSession, MarkdownTextView, NativeMarkdownEditor.Coordinator) {
        let directory = try TemporaryVault.make(prefix: "EditorTextMove", files: ["Thermodynamics.md": noteText], for: self).root
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let path = try VaultPath("Thermodynamics.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = viewMode

        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window

        try await waitUntil { self.editors(in: controller.view).contains { editor in editor.text == session.text && editor.bounds.width > 0 } }
        let editor = try XCTUnwrap(editors(in: controller.view).first { editor in editor.text == session.text })
        let coordinator = try XCTUnwrap(editor.textDropDelegate as? NativeMarkdownEditor.Coordinator, "The editor takes drops of its own text.")
        XCTAssertTrue(editor.pasteDelegate === coordinator, "Drops of text pass through the editor's paste delegate.")
        editor.becomeFirstResponder()
        return (session, editor, coordinator)
    }

    private func editors(in view: UIView) -> [MarkdownTextView] {
        view.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + editors(in: child) }.filter { editor in editor.window != nil }
    }
}
#endif
