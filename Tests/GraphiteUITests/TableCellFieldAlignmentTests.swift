/**
 * File: TableCellFieldAlignmentTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A Live Preview table's edited cell keeps its column's alignment: its field puts the text in the middle of a
 *              `:---:` column and at the right of a `---:` one, header included, as the cell is drawn, and follows a changed
 *              delimiter row.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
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

    /// The longest word of a column is as wide as the column's cells: in a centred column AppKit broke it in two as it was edited.
    func testACentredWordAsWideAsItsColumnStaysOnOneLineWhileItIsEdited() async throws {
        let font = NSFont.systemFont(ofSize: 16, weight: .semibold), word = "Wort"
        let width = ceil((word as NSString).size(withAttributes: [.font: font]).width)
        for alignment in [NSTextAlignment.natural, .center, .right] {
            let cell = TableCellTextField(text: .constant(word), font: font, focusRequest: 1, caret: { .end }, handleKey: { _ in false },
                                          alignment: alignment, focusDidChange: { _ in })
            let host = NSHostingView(rootView: cell.frame(width: width))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = host
            self.window = window
            try await waitUntil("the cell's field takes the keyboard", timeoutSeconds: 5) {
                host.layoutSubtreeIfNeeded()
                return Self.cellField(in: host)?.currentEditor() != nil
            }
            let field = try XCTUnwrap(Self.cellField(in: host)), fieldEditor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            let layoutManager = try XCTUnwrap(fieldEditor.layoutManager), textContainer = try XCTUnwrap(fieldEditor.textContainer)
            layoutManager.ensureLayout(for: textContainer)
            let lineHeight = layoutManager.defaultLineHeight(for: font)
            XCTAssertLessThan(layoutManager.usedRect(for: textContainer).height, 1.5 * lineHeight, "The word is on one line, alignment \(alignment.rawValue)")
            XCTAssertLessThan(field.frame.height, 1.5 * lineHeight, "The cell is one line high, alignment \(alignment.rawValue)")
        }
    }

    /// AppKit ends the editing of a field given another alignment and leaves the alignment as it was: after Tab from a
    /// column at the left to a centred one, the first letter took the keyboard away from the cell.
    func testTabToAColumnAlignedOtherwiseKeepsTheKeyboardInTheCell() async throws {
        editor.beginEditing(TableCellPosition(row: 1, column: 0))
        var timesLeft = 0
        let host = NSHostingView(rootView: CellField(editor: editor, focusDidChange: { isFocused in if !isFocused { timesLeft += 1 } }).frame(width: 240))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        self.window = window
        func fieldEditor() -> NSTextView? { Self.cellField(in: host)?.currentEditor() as? NSTextView }
        try await waitUntil("the cell's field takes the keyboard", timeoutSeconds: 5) {
            host.layoutSubtreeIfNeeded()
            return fieldEditor() != nil
        }
        let none = NSRange(location: NSNotFound, length: 0)
        for (column, alignment) in [(1, NSTextAlignment.center), (2, .right)] {
            fieldEditor()?.doCommand(by: #selector(NSResponder.insertTab(_:)))
            XCTAssertEqual(editor.editingCell, TableCellPosition(row: 1, column: column))
            try await waitUntil("the field takes the column's alignment", timeoutSeconds: 5) {
                host.layoutSubtreeIfNeeded()
                return Self.cellField(in: host)?.alignment == alignment
            }
            XCTAssertEqual(fieldEditor()?.selectedRange(), NSRange(location: 0, length: 1), "Tab selects the cell's text.")
            for typed in ["x", "xy"] {
                fieldEditor()?.insertText(String(typed.suffix(1)), replacementRange: none)
                try await waitUntil("the letter reaches the cell", timeoutSeconds: 5) {
                    host.layoutSubtreeIfNeeded()
                    return self.editor.draftText == typed
                }
                XCTAssertEqual(fieldEditor()?.string, typed)
            }
        }
        XCTAssertEqual(timesLeft, 0)
    }

    private struct CellField: View {
        @Bindable var editor: LivePreviewTableEditor
        var focusDidChange: (Bool) -> Void = { _ in }
        var body: some View {
            TableCellTextField(text: $editor.draftText, font: .systemFont(ofSize: 16), focusRequest: editor.focusRequest, caret: { [editor] in editor.caret },
                               handleKey: editor.handle, actions: editor.fieldActions, hidesCaret: editor.hasCellSelection,
                               alignment: editor.editingCellAlignment.cellFieldTextAlignment, focusDidChange: focusDidChange)
        }
    }

    private static func cellField(in view: NSView) -> TableCellMacTextField? {
        if let field = view as? TableCellMacTextField { return field }
        return view.subviews.lazy.map(cellField(in:)).first { found in found != nil } ?? nil
    }
    #endif
}
