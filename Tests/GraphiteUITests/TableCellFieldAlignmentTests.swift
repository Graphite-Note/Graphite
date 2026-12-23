/**
 * File: TableCellFieldAlignmentTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A Live Preview table's edited cell keeps its column's alignment: its field puts the text in the middle of a
 *              `:---:` column and at the right of a `---:` one, header included, as the cell is drawn, and follows a changed
 *              delimiter row.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class TableCellFieldAlignmentTests: XCTestCase {
    private var source = "| Name | Middle | Count |\n| ---- | :---: | ---: |\n| alpha | 1 | 2 |\n"
    private let editor = LivePreviewTableEditor()
    #if os(macOS)
    private var window: NSWindow?
    #endif

    override func setUp() async throws {
        try await super.setUp()
        viewUpdates()
        try await waitUntil("the editor reads the column alignments", timeoutSeconds: 5) {
            self.editor.columnAlignments == [.none, .center, .right]
        }
    }

    #if os(macOS)
    override func tearDown() async throws {
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        try await super.tearDown()
    }
    #endif

    private func viewUpdates() {
        editor.update(source: source, textSize: 16, sourceEditing: RenderedBlockSourceEditing(replaceSource: { [unowned self] _, transform in
            self.source = transform(self.source) ?? self.source
            self.viewUpdates()
        }, setIsEditingInView: { _, _ in }))
    }

    func testTheEditedCellTakesItsColumnsAlignmentHeaderIncluded() {
        editor.beginEditing(TableCellPosition(row: 1, column: 0))
        XCTAssertEqual(editor.editingCellAlignment, .none)
        XCTAssertEqual(editor.editingCellAlignment.cellFieldTextAlignment, .natural)
        editor.beginEditing(TableCellPosition(row: 1, column: 1))
        XCTAssertEqual(editor.editingCellAlignment.cellFieldTextAlignment, .center)
        editor.beginEditing(TableCellPosition(row: 1, column: 2))
        XCTAssertEqual(editor.editingCellAlignment.cellFieldTextAlignment, .right)
        editor.beginEditing(TableCellPosition(row: 0, column: 2))
        XCTAssertEqual(editor.editingCellAlignment.cellFieldTextAlignment, .right, "The header cell is drawn with its column's alignment too.")
        XCTAssertEqual(MarkdownTable.ColumnAlignment.left.cellFieldTextAlignment, .natural)
    }

    func testAChangedDelimiterRowReachesTheEditedCell() async throws {
        editor.beginEditing(TableCellPosition(row: 1, column: 2))
        source = source.replacingOccurrences(of: "| ---: |", with: "| :--- |")
        viewUpdates()
        try await waitUntil("the edited cell follows the column's new alignment", timeoutSeconds: 5) {
            self.editor.editingCellAlignment == .left
        }
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: 2))
    }

    #if os(macOS)
    /// The Mac's cell field draws its text with the alignment it is given: before, every cell was edited at its left edge,
    /// so the text of a centred or right-aligned cell jumped when its editor opened.
    func testTheMacFieldDrawsItsTextWithTheColumnsAlignment() async throws {
        editor.beginEditing(TableCellPosition(row: 1, column: 1))
        let host = NSHostingView(rootView: CellField(editor: editor).frame(width: 240))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        self.window = window
        var field: TableCellMacTextField?
        try await waitUntil("the cell's field is made", timeoutSeconds: 5) {
            host.layoutSubtreeIfNeeded()
            field = Self.cellField(in: host)
            return field != nil
        }
        XCTAssertEqual(try XCTUnwrap(field).alignment, .center)
        editor.beginEditing(TableCellPosition(row: 1, column: 2))
        try await waitUntil("the field takes the next column's alignment", timeoutSeconds: 5) {
            host.layoutSubtreeIfNeeded()
            return Self.cellField(in: host)?.alignment == .right
        }
    }

    private struct CellField: View {
        @Bindable var editor: LivePreviewTableEditor
        var body: some View {
            TableCellTextField(text: $editor.draftText, font: .systemFont(ofSize: 16), focusRequest: editor.focusRequest, caret: { [editor] in editor.caret },
                               handleKey: editor.handle, actions: editor.fieldActions, hidesCaret: editor.hasCellSelection,
                               alignment: editor.editingCellAlignment.cellFieldTextAlignment, focusDidChange: { _ in })
        }
    }

    private static func cellField(in view: NSView) -> TableCellMacTextField? {
        if let field = view as? TableCellMacTextField { return field }
        return view.subviews.lazy.map(cellField(in:)).first { found in found != nil } ?? nil
    }
    #endif
}
