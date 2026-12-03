/**
 * File: PhoneKeyboardPanelTableCellHostedTests.swift
 * --------------------------------------------------
 * Layer: Tests
 * Description: The iPhone's keyboard bar while a Live Preview table's cell editor has the keyboard: the block button
 *              names the table, the block pad stands in for that cell editor's keyboard, and its table commands edit
 *              the table.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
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
        XCTAssertNil(cell.inputView, "The lit button again: the cell editor's keyboard is back.")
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

    // MARK: Hosting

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
