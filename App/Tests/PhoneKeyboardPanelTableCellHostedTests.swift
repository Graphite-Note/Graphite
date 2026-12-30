/**
 * File: PhoneKeyboardPanelTableCellHostedTests.swift
 * --------------------------------------------------
 * Layer: Tests
 * Description: The iPhone's keyboard bar while a Live Preview table's cell editor has the keyboard: the block button
 *              names the table, the block pad stands in for that cell editor's keyboard, its table commands edit the
 *              table, and the bar's other commands act on the cell, never at the note's own cursor.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
@testable import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// A table inserted on the phone opens its rendered grid with the header's first cell edited (`NewTableCellEditing`):
/// the real cell editor, `TableCellTextView`, inside the note's text view.
@MainActor
final class PhoneKeyboardPanelTableCellHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testTheBlockPadServesARenderedTablesCellEditor() async throws {
        // The writing panels are the iPhone's; an iPad's keyboard has its own row (`EditorKeyboardToolbar`).
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let (session, textView) = try await openNote("Intro line\n")
        textView.beginEditing()
        session.selection = NSRange(location: (session.text as NSString).length, length: 0)
        session.insertBlockFromMenu(EditorContextMenuContent.tableBlock)
        var cellEditor: TableCellTextView?
        try await waitUntil("the table's first cell takes the keyboard") {
            cellEditor = self.descendants(of: textView, matching: TableCellTextView.self).first { editor in editor.isFirstResponder }
            return cellEditor != nil
        }
        let cell = try XCTUnwrap(cellEditor)
        XCTAssertTrue(MarkdownTextView.enclosing(cell) === textView, "The cell's editor is inside the note's text view.")
        let bar = try XCTUnwrap(textView.inputAccessoryView as? PhoneKeyboardBar)
        bar.noteDidChange()
        XCTAssertEqual(bar.state.block, .table)
        XCTAssertEqual(bar.state.tableCell, TableCellPosition(row: 0, column: 0))
        XCTAssertEqual(bar.buttons[.blocks]?.accessibilityValue, "Table", "The block button names the table, not ¶.")

        bar.togglePanel(.blocks)
        XCTAssertTrue(cell.inputView is KeyboardPanelsView, "The block pad stands in for the cell editor's keyboard.")
        XCTAssertNil(textView.inputView, "Not the note's, which does not have the keyboard.")
        XCTAssertTrue(textView.keyboardPanelHost === cell)
        let pad = try XCTUnwrap(bar.panels?.blockPad)
        let addRowBelow = try XCTUnwrap(descendants(of: pad, matching: UIButton.self).first { button in
            button.accessibilityLabel == "Add Row Below" && !button.isHiddenInAncestors(upTo: pad)
        }, "The table's commands are on the pad.")
        XCTAssertTrue(addRowBelow.isEnabled)
        let tableLinesBefore = tableLineCount(in: textView.text)
        addRowBelow.sendActions(for: .primaryActionTriggered)
        try await waitUntil("the table gains a row") { self.tableLineCount(in: textView.text) == tableLinesBefore + 1 }
        try await waitUntil("the session has it") { self.tableLineCount(in: session.text) == tableLinesBefore + 1 }

        bar.showKeyboard()
        try await waitUntil("the lit button again: the cell editor's keyboard is back") { cell.inputView == nil }
        XCTAssertNil(textView.keyboardPanelHost)
    }

    /// An undo or a table command builds the cell editors again: the editor that held the pad leaves the window before
    /// it ends editing, so its end does not reach the bar. The next cell editor to take the keyboard closes the pad, so
    /// the block button is not left lit over the keyboard (seen in the simulator on 2026-12-03).
    func testACellEditorBuiltAgainClosesThePadItsOldEditorHeld() async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let (session, textView) = try await openNote("Intro line\n")
        textView.beginEditing()
        session.selection = NSRange(location: (session.text as NSString).length, length: 0)
        session.insertBlockFromMenu(EditorContextMenuContent.tableBlock)
        var cellEditor: TableCellTextView?
        try await waitUntil("the table's first cell takes the keyboard") {
            cellEditor = self.descendants(of: textView, matching: TableCellTextView.self).first { editor in editor.isFirstResponder }
            return cellEditor != nil
        }
        let cell = try XCTUnwrap(cellEditor)
        let bar = try XCTUnwrap(textView.inputAccessoryView as? PhoneKeyboardBar)
        bar.noteDidChange()
        bar.togglePanel(.blocks)
        XCTAssertEqual(bar.shownPanel, .blocks)

        cell.removeFromSuperview()
        XCTAssertFalse(cell.isFirstResponder)
        textView.keyboardPanelTargetDidBeginEditing()
        XCTAssertNil(bar.shownPanel, "The pad's text view lost the keyboard, so the block button goes out.")
        XCTAssertNil(textView.keyboardPanelHost)
        XCTAssertNil(cell.inputView)
    }

    /// The note keeps the cursor it had before the cell was edited: Bold wrote its asterisks there, and the bin deleted
    /// the paragraph there.
    func testTheBarsCommandsActOnTheCellBeingEditedNotAtTheNotesCursor() async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let (session, textView, cell, bar) = try await editNewTable()
        cell.selectedRange = NSRange(location: 0, length: (cell.text as NSString).length)
        cell.insertText("Name")
        cell.selectedRange = NSRange(location: 0, length: 4)
        bar.perform(.bold, changesText: true)
        XCTAssertEqual(cell.text, "**Name**")
        XCTAssertEqual(cell.selectedRange, NSRange(location: 2, length: 4))
        XCTAssertTrue(bar.panelState.selection.hasSelection, "Selection mode's Copy and bin are for the cell's selection.")
        try await waitUntil("the note has the bold cell") { session.text.contains("| **Name** |") }
        bar.perform(.heading(1), changesText: true)
        XCTAssertEqual(cell.text, "**Name**", "A cell holds no heading.")
        XCTAssertTrue(textView.text.hasPrefix("Intro line\n"), textView.text)
        XCTAssertFalse(textView.text.contains("# "), textView.text)

        bar.togglePanel(.blocks)
        XCTAssertTrue(textView.keyboardPanelHost === cell)
        bar.perform(.deleteBlock, changesText: true)
        try await waitUntil("the bin takes the table") { self.tableLineCount(in: session.text) == 0 }
        XCTAssertTrue(textView.isFirstResponder, "The keyboard stays, for the note, its cursor where the table was.")
        XCTAssertGreaterThanOrEqual(textView.selectedRange.location, ("Intro line\n" as NSString).length)
        XCTAssertNil(bar.shownPanel, "The block button is not left lit for a pad that went with the cell.")
        XCTAssertTrue(session.text.hasPrefix("Intro line\n"), session.text)
    }

    func testABlockInsertedWhileACellIsEditedGoesBelowTheTable() async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let (session, _, _, bar) = try await editNewTable()
        let tableLines = tableLineCount(in: session.text)
        bar.perform(.insertCodeBlock, changesText: true)
        try await waitUntil("the code block is in the note") { session.text.contains("```") }
        let text = session.text as NSString
        XCTAssertGreaterThan(text.range(of: "```").location, text.range(of: "|", options: .backwards).location, session.text)
        XCTAssertEqual(tableLineCount(in: session.text), tableLines)
    }

    /// The Add button of the note's navigation bar.
    func testTheNoteBarsAddWhileACellIsEditedGoesToTheCellOrBelowTheTable() async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let (session, textView, cell, _) = try await editNewTable()
        let runner = NoteAddEntryRunner(session: session, actions: EditorActions(), run: { _ in XCTFail("Not at the note's cursor") },
                                        editingMode: .livePreview)
        cell.selectedRange = NSRange(location: 0, length: (cell.text as NSString).length)
        runner.performFromNoteBar(.linkToNote)
        XCTAssertTrue(cell.text.contains("[["), cell.text)
        runner.performFromNoteBar(.base)
        try await waitUntil("the base is in the note") { session.text.contains("```base") }
        let text = session.text as NSString
        XCTAssertGreaterThan(text.range(of: "```base").location, text.range(of: "|", options: .backwards).location, session.text)
        XCTAssertTrue(textView.text.hasPrefix("Intro line\n"), textView.text)
    }

    /// Half a second after the last letter the cell is written into the note and the table drawn from it. The table was built
    /// again then, its new field selected all of the new table's cell, and the next letter replaced what had been typed.
    func testTypingGoesOnInACellAfterAPauseThatWroteItIntoTheNote() async throws {
        let (session, textView) = try await openNote("Intro line\n")
        textView.beginEditing()
        try insertTableEditingItsFirstCell(in: session)
        func focusedCell() -> TableCellTextView? {
            descendants(of: textView, matching: TableCellTextView.self).first { cell in cell.isFirstResponder }
        }
        try await waitUntil("the table's first cell takes the keyboard, its text selected") {
            guard let cell = focusedCell(), !cell.text.isEmpty else { return false }
            return cell.selectedRange == NSRange(location: 0, length: (cell.text as NSString).length)
        }
        let cell = try XCTUnwrap(focusedCell())
        cell.insertText("Nam")
        let editor = try XCTUnwrap(session.blockViews.tableCellCommandTarget?.editor)
        try await waitUntil("the table is drawn from the note") {
            session.text.contains("| Nam |") && editor.tableSource?.contains("| Nam |") == true
        }
        // A field made again takes the keyboard after the update it is made in.
        for _ in 0..<5 {
            await Task.yield()
            window?.layoutIfNeeded()
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }

        XCTAssertTrue(focusedCell() === cell, "The same field.")
        XCTAssertEqual(focusedCell()?.selectedRange, NSRange(location: 3, length: 0))
        focusedCell()?.insertText("e")
        try await waitUntil("the note has the whole word") { session.text.contains("| Name |") }
    }

    /// A cell opened with its text selected had all of it selected again when the note's cell changed, as by a sync, and
    /// the next letter replaced the text.
    func testTheCaretStaysInACellWhoseTextChangesInTheNote() async throws {
        let (session, textView) = try await openNote("Intro line\n")
        textView.beginEditing()
        try insertTableEditingItsFirstCell(in: session)
        func focusedCell() -> TableCellTextView? {
            descendants(of: textView, matching: TableCellTextView.self).first { cell in cell.isFirstResponder }
        }
        try await waitUntil("the table's first cell takes the keyboard, its text selected") {
            guard let cell = focusedCell(), !cell.text.isEmpty else { return false }
            return cell.selectedRange == NSRange(location: 0, length: (cell.text as NSString).length)
        }
        focusedCell()?.insertText("Name")
        try await waitUntil("the note has the word") { session.text.contains("| Name |") }

        session.text = session.text.replacingOccurrences(of: "| Name |", with: "| Full Name |")
        try await waitUntil("the cell shows the note's text") { focusedCell()?.text == "Full Name" }
        XCTAssertEqual(focusedCell()?.selectedRange, NSRange(location: 9, length: 0))
    }

    /// The table's view stayed over the text with the keyboard after the table was gone, and the text typed there was lost.
    func testUndoingATablesInsertionTakesItsViewAwayAndGivesTheNoteTheKeyboard() async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let (session, textView) = try await openNote("Intro line\n")
        textView.beginEditing()
        session.selection = NSRange(location: (session.text as NSString).length, length: 0)
        session.insertBlockFromMenu(EditorContextMenuContent.tableBlock)
        try await waitUntil("the table's first cell takes the keyboard") {
            self.descendants(of: textView, matching: TableCellTextView.self).contains { editor in editor.isFirstResponder }
        }
        let cell = try XCTUnwrap(descendants(of: textView, matching: TableCellTextView.self).first { editor in editor.isFirstResponder })
        cell.undoManager?.undo()
        try await waitUntil("the insertion is undone") { self.tableLineCount(in: textView.text) == 0 }
        try await waitUntil("the table's view leaves the note") { self.descendants(of: textView, matching: TableCellTextView.self).isEmpty }
        XCTAssertTrue(textView.isFirstResponder, "The next key goes into the note.")
        textView.insertText("typed")
        try await waitUntil("what is typed is in the note") { session.text.contains("typed") }
    }

    // MARK: Hosting

    /// What a table inserted from a menu does on the iPhone (`NewTableCellEditing.gridInsertion`), on the iPad too.
    private func insertTableEditingItsFirstCell(in session: MarkdownSession) throws {
        let source = session.text as NSString
        let blockEdit = MarkdownSession.menuBlockEdit(EditorContextMenuContent.tableBlock, in: source, after: source.length)
        let insertion = try XCTUnwrap(NewTableCellEditing.insertionLeavingTheGrid(blockEdit, in: source))
        session.newTableCellEditing.request(tableStartingAt: insertion.tableStart)
        session.request(EditorInsertion(text: insertion.edit.replacement, range: insertion.edit.range, selectionAfter: insertion.edit.selectionAfter))
    }

    /// A new table below a line of text, its first cell being edited.
    private func editNewTable() async throws -> (MarkdownSession, MarkdownTextView, TableCellTextView, PhoneKeyboardBar) {
        let (session, textView) = try await openNote("Intro line\n")
        textView.beginEditing()
        session.selection = NSRange(location: (session.text as NSString).length, length: 0)
        session.insertBlockFromMenu(EditorContextMenuContent.tableBlock)
        var cellEditor: TableCellTextView?
        try await waitUntil("the table's first cell takes the keyboard") {
            cellEditor = self.descendants(of: textView, matching: TableCellTextView.self).first { editor in editor.isFirstResponder }
            return cellEditor != nil
        }
        return (session, textView, try XCTUnwrap(cellEditor), try XCTUnwrap(textView.inputAccessoryView as? PhoneKeyboardBar))
    }

    private func tableLineCount(in text: String) -> Int {
        text.components(separatedBy: "\n").filter { line in line.hasPrefix("|") }.count
    }

    private func openNote(_ text: String) async throws -> (MarkdownSession, MarkdownTextView) {
        let directory = try TemporaryVault.make(prefix: "PanelTableCell", for: self).root
        try Data(text.utf8).write(to: directory.appendingPathComponent("Table.md"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        let index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: directory)
        let path = try VaultPath("Table.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        let controller = UIHostingController(rootView: AnyView(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        var editor: MarkdownTextView?
        try await waitUntil("the note is shown") {
            editor = self.descendants(of: controller.view, matching: MarkdownTextView.self).first { editor in
                editor.window != nil && editor.text == session.text && editor.bounds.width > 0
            }
            return editor != nil
        }
        return (session, try XCTUnwrap(editor))
    }

    private func descendants<View: UIView>(of parent: UIView, matching type: View.Type) -> [View] {
        parent.subviews.flatMap { child in ((child as? View).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }
}

private extension UIView {
    func isHiddenInAncestors(upTo container: UIView) -> Bool {
        var current: UIView? = self
        while let view = current, view !== container {
            if view.isHidden { return true }
            current = view.superview
        }
        return false
    }
}
#endif
