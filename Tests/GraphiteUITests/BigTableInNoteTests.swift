/**
 * File: BigTableInNoteTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: A table of many rows (Textual patch 67) as a person meets it: no row that can be seen is blank, every cell is
 *              as high as it was measured, a selection goes through rows that come and go, and a cell keeps its field.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI
@testable import Textual

@MainActor
final class BigTableInNoteTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.contentView = nil
        window = nil
        try await super.tearDown()
    }

    // MARK: Showing a note

    @Observable
    final class Note {
        var text: String
        /// How a canvas shows a card: magnified and moved without a new layout.
        var magnification: CGFloat = 1
        var top: CGFloat = 0
        /// The height of what stands above the text.
        var heightAbove: CGFloat = 0

        init(_ text: String) { self.text = text }
    }

    private final class Recorder {
        var layout: StructuredText.TableLayout?
    }

    private struct ShownNote: View {
        let note: Note
        let recorder: Recorder
        let width: CGFloat
        let height: CGFloat
        let isWhole: Bool

        var body: some View {
            ScrollView {
                Color.clear.frame(height: note.heightAbove)
                ObsidianMarkdownText(markdown: LivePreviewText.prepared(note.text, colorsEnabled: true, paletteHexByName: [:], usesStrictLineBreaks: true, place: nil), root: URL(filePath: "/Vault"), textSize: 16, navigate: { _, _ in }, scrollToHeading: { _ in })
                    .environment(\.mostTableRowsMadeAtOnce, isWhole ? .max : 60)
                    .overlayPreferenceValue(StructuredText.TableCell.BoundsKey.self) { bounds in
                        GeometryReader { geometry in
                            let _ = recorder.layout = StructuredText.TableLayout(bounds, geometry: geometry)
                            Color.clear
                        }
                    }
                    .frame(width: width, alignment: .leading)
            }
            .frame(width: width, height: height)
            .scaleEffect(note.magnification, anchor: .topLeading)
            .offset(y: note.top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The note in a window 600 points high that is never on screen.
    @discardableResult
    private func show(_ note: Note, width: CGFloat = 500, height: CGFloat = 600, isWhole: Bool = false) -> Recorder {
        let recorder = Recorder()
        show(ShownNote(note: note, recorder: recorder, width: width, height: height, isWhole: isWhole), width: width)
        return recorder
    }

    private func show(_ content: some View, width: CGFloat) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: content)
        self.window = window
        layOut()
    }

    private func layOut() {
        window?.contentView?.layoutSubtreeIfNeeded()
        window?.displayIfNeeded()
    }

    private func waitUntilLaidOut(_ description: String, _ condition: @escaping () -> Bool) async throws {
        try await waitUntil(description) {
            self.layOut()
            return condition()
        }
    }

    private func first<Wanted: NSView>(_: Wanted.Type, where isWanted: @escaping (Wanted) -> Bool = { _ in true }) -> Wanted? {
        func search(_ view: NSView) -> Wanted? {
            if let wanted = view as? Wanted, isWanted(wanted) { return wanted }
            return view.subviews.lazy.compactMap(search).first
        }
        return window?.contentView.flatMap(search)
    }

    private var rows: StructuredText.TableRows? { first(StructuredText.TableVisibleAreaView.self)?.rows }

    private func scroll(to verticalPosition: CGFloat) throws {
        let scrollView = try XCTUnwrap(first(NSScrollView.self))
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: verticalPosition))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private static func table(header: [String], rows: [[String]]) -> String {
        ([header, header.map { _ in "---" }] + rows).map { cells in "| " + cells.joined(separator: " | ") + " |\n" }.joined()
    }

    // MARK: Heights

    /// Cells that were measured higher, lower or narrower than their views are.
    func testCellsOfEveryKindAreAsHighAsTheyWereMeasured() throws {
        let kinds = ["see [the page](https://example.com) beside $$\\int_0^1 f(x)\\,dx$$", "<br>", "<br><br>", "one<br>two", "`code` and $\\frac{a}{b}$", "**bold** 😀 中文 words"]
        for firstHeader in ["Kind", "\u{0623}\u{062D}\u{0645}\u{062F}"] {
            let markdown = Self.table(header: [firstHeader, "Number"], rows: (0..<90).map { row in [kinds[row % kinds.count], "\(row)"] })
            for width: CGFloat in [120, 480] {
                let whole = try XCTUnwrap(show(Note(markdown), width: width, isWhole: true).layout)
                let onDemand = try XCTUnwrap(show(Note(markdown), width: width).layout)
                XCTAssertNotNil(rows, "The table makes its rows another way than the test means.")
                for row in whole.rowIndices {
                    XCTAssertEqual(onDemand.rowBounds(row).height, whole.rowBounds(row).height, accuracy: 0.6, "row \(row) \(kinds[max(row - 1, 0) % kinds.count]) at \(width) points")
                }
                XCTAssertEqual(onDemand.columnBounds(0).width, whole.columnBounds(0).width, accuracy: 1)
            }
        }
    }

    /// The same text in seven columns of seven widths: its height in the first was forgotten when the last was measured.
    func testATextInManyColumnsKeepsItsHeightInEach() throws {
        let words = ["short", "longer words", "a much longer word", "wavelengths", "semiconductors", "photolithography", "electromagnetically"]
        let header = words.indices.map { column in words[column] + String(repeating: "x", count: column * 4) + " and some more words beside it to share the width" }
        let same = Array(repeating: "the same text that wraps over some lines in every column", count: words.count)
        let markdown = Self.table(header: header, rows: Array(repeating: same, count: 80))
        let whole = try XCTUnwrap(show(Note(markdown), width: 1_100, isWhole: true).layout)
        let onDemand = try XCTUnwrap(show(Note(markdown), width: 1_100).layout)
        XCTAssertGreaterThan(whole.rowBounds(70).height, 80, "The text has to wrap for this to say anything.")
        XCTAssertEqual(onDemand.rowBounds(70).height, whole.rowBounds(70).height, accuracy: 1)
    }

    /// SwiftUI tells no width for a right-to-left text with an empty line, which ended the app also with a table of one row.
    func testAnEmptyLineInARightToLeftTableHasAWidth() throws {
        for cell in ["<br>", "\u{0623}\u{062D}\u{0645}\u{062F}<br><br>\u{0623}\u{062D}\u{0645}\u{062F}"] {
            let markdown = Self.table(header: ["\u{0623}\u{062D}\u{0645}\u{062F}"], rows: [[cell]])
            XCTAssertLessThan(try XCTUnwrap(show(Note(markdown)).layout).columnBounds(0).width, 200)
        }
    }

    /// Two spaces between words made an empty line of the copy that tells how narrow a cell can be.
    func testAColumnOfARightToLeftTableWrapsWhereWordsHaveTwoSpacesBetweenThem() throws {
        let markdown = Self.table(header: ["\u{0627}\u{0644}\u{0627}\u{0633}\u{0645}"], rows: [["one  two three four five six seven eight nine ten eleven twelve"]])
        XCTAssertLessThanOrEqual(try XCTUnwrap(show(Note(markdown), width: 160).layout).columnBounds(0).width, 160)
    }

    // MARK: No blank rows

    private static let longTable = table(header: ["Number", "Text"], rows: (1...300).map { row in ["\(row)", "words of row \(row)"] })

    /// A card shows as much of its note as it is high, however small or far up the canvas shows it.
    func testATableInACardOfACanvasHasTheRowsTheCardShows() async throws {
        let note = Note(Self.longTable)
        show(note, height: 1_800)
        for (magnification, top, offset) in [(0.3, 0.0, 0.0), (0.3, 0, 5_000), (1, -1_100, 5_000), (2.5, -100, 2_000)] {
            note.magnification = magnification
            note.top = top
            layOut()
            try scroll(to: offset)
            try await waitUntilLaidOut("the rows from \(offset) at \(magnification) are made") {
                guard let rows = self.rows, let placed = rows.placed else { return false }
                let shown = placed.rows(from: offset + 1, to: offset + 1_799)
                return rows.builtRows.lowerBound <= shown.lowerBound && rows.builtRows.upperBound >= shown.upperBound
            }
        }
    }

    /// A callout above is folded, or a lazy stack finds a block above lower than it took it to be: the note stays where it
    /// is scrolled to, and the table moves under it.
    func testATableThatIsMovedInsideItsNoteHasTheRowsThatCanBeSeenNow() async throws {
        let note = Note(Self.longTable)
        note.heightAbove = 4_000
        show(note)
        for (heightAbove, offset) in [(4_000.0, 4_500.0), (0, 4_500), (3_000, 4_500), (1_500, 4_500)] {
            note.heightAbove = heightAbove
            try scroll(to: offset)
            try await waitUntilLaidOut("the rows under \(heightAbove) points are made") {
                guard let rows = self.rows, let placed = rows.placed else { return false }
                let shown = placed.rows(from: offset - heightAbove + 1, to: offset - heightAbove + 570)
                return rows.builtRows.lowerBound <= shown.lowerBound && rows.builtRows.upperBound >= shown.upperBound
            }
        }
    }

    /// Accessibility knows only what has a view: VoiceOver read no further than the rows near the visible part.
    func testVoiceOverHasEveryRow() async throws {
        HostedAccessibility.turnOn(for: self)
        try HostedAccessibility.claimVoiceOverIsOn(for: self)
        show(Note(Self.longTable))
        let content = try XCTUnwrap(window?.contentView)
        try await waitUntilLaidOut("the last row can be read") {
            HostedAccessibility.elements(in: content).contains { element in element.label == "words of row 300" || element.value == "words of row 300" }
        }
    }

    // MARK: Selecting

    private static let wrappingTable = table(header: ["Number", "Text", "Third"], rows: (1...200).map { row in
        ["\(row)", "this is **bold \(row)** and [a link](https://example.com/\(row)) in a cell that wraps around to several lines of text", "plain \(row)"]
    })

    private func selectedText(in view: NSTextInteractionView) -> String { view.model.selectedRange.map { range in view.model.text(in: range) } ?? "" }

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint, in view: NSView, clickCount: Int = 1) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                         context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1))
    }

    private func interactionView() throws -> NSTextInteractionView {
        try XCTUnwrap(first(NSTextInteractionView.self) { view in view.bounds.height > 3_000 })
    }

    /// Where the lines of row 5's second cell are, in the table.
    private func pointInRowFive() throws -> CGPoint {
        let layoutCollection = try XCTUnwrap(rows).placed
        let placed = try XCTUnwrap(layoutCollection)
        return CGPoint(x: placed.columnMinX[1] + placed.columnWidths[1] / 2, y: placed.rowMinY[5] + placed.rowHeights[5] - 12)
    }

    /// The cell a selection starts in is let go as the note scrolls, and has one line where it had several. The place in it that
    /// was kept from then was looked for in the new text, past its end, which ended the app.
    func testASelectionIsDraggedFarBeyondTheCellItStartsIn() async throws {
        show(Note(Self.wrappingTable))
        let view = try interactionView(), start = try pointInRowFive()
        view.mouseDown(with: try mouseEvent(.leftMouseDown, at: start, in: view))
        view.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: CGPoint(x: start.x, y: start.y + 150), in: view))
        let beginning = String(selectedText(in: view).prefix(20))
        XCTAssertFalse(beginning.isEmpty)
        var lastLength = 0
        for offset: CGFloat in [1_000, 2_000, 4_000, 6_000] {
            try scroll(to: offset)
            try await waitUntilLaidOut("the rows at \(offset) are made") { self.rows?.placed.map { placed in self.rows?.builtRows.contains(placed.rows(from: offset + 300, to: offset + 300).lowerBound) == true } ?? false }
            view.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: CGPoint(x: start.x, y: offset + 300), in: view))
            let selected = selectedText(in: view)
            XCTAssertGreaterThan(selected.count, lastLength)
            XCTAssertTrue(selected.hasPrefix(beginning), "The selection starts where the pointer went down: \(selected.prefix(40))")
            lastLength = selected.count
        }
        XCTAssertFalse(try XCTUnwrap(rows).builtRows.contains(5), "The row it starts in has to be let go for this to say anything.")
        view.mouseUp(with: try mouseEvent(.leftMouseUp, at: start, in: view))
    }

    func testShiftDownGoesOnThroughTheWholeTable() async throws {
        show(Note(Self.wrappingTable))
        let view = try interactionView(), start = try pointInRowFive()
        view.mouseDown(with: try mouseEvent(.leftMouseDown, at: start, in: view, clickCount: 2))
        view.mouseUp(with: try mouseEvent(.leftMouseUp, at: start, in: view, clickCount: 2))
        var lastLength = 0
        for press in 1...240 {
            view.moveDownAndModifySelection(nil)
            if press.isMultiple(of: 8) {
                layOut()
                await Task.yield()
            }
            let length = selectedText(in: view).count
            XCTAssertGreaterThanOrEqual(length, lastLength, "press \(press)")
            lastLength = length
        }
        XCTAssertGreaterThan(lastLength, 2_000)
    }

    /// Another app takes rows away while everything is selected: the end of the selection is in none of the texts left.
    func testRowsAreTakenAwayWhileEverythingIsSelected() async throws {
        let note = Note(Self.wrappingTable)
        show(note)
        let view = try interactionView()
        view.selectAll(nil)
        XCTAssertTrue(selectedText(in: view).contains("plain 200"))
        try scroll(to: 30)
        layOut()
        note.text = note.text.components(separatedBy: "\n").prefix(150).joined(separator: "\n") + "\n"
        try await waitUntilLaidOut("the rows are gone") { self.rows?.contents.count == 149 }
        XCTAssertFalse(selectedText(in: view).contains("plain 200"))
    }

    // MARK: Editing

    private struct EditedTable: View {
        let note: Note
        let environment: LivePreviewEnvironment
        let editor: LivePreviewTableEditor

        var body: some View {
            ScrollView {
                RenderedMarkdownBlock(markdown: note.text, environment: environment)
                    .environment(\.livePreviewTableEditor, editor)
                    .coordinateSpace(.named(LivePreviewTableEditor.blockCoordinateSpaceName))
                    .frame(width: 500, alignment: .leading)
            }
            .frame(width: 500, height: 600)
        }
    }

    /// A table of 60 rows is made whole and one of 61 on demand: the cell being typed in keeps its field and what was typed.
    func testTheCellBeingTypedInKeepsItsFieldAsTheTableBecomesABigOneAndASmallOneAgain() async throws {
        let note = Note(Self.table(header: ["Number", "Text"], rows: (1...59).map { row in ["\(row)", "words of row \(row)"] }))
        let editor = LivePreviewTableEditor()
        func viewUpdates() {
            editor.update(source: note.text, textSize: 16, sourceEditing: RenderedBlockSourceEditing(replaceSource: { _, transform in
                note.text = transform(note.text) ?? note.text
                viewUpdates()
            }, setIsEditingInView: { _, _ in }))
        }
        viewUpdates()
        let environment = LivePreviewEnvironment(root: try TemporaryVault.make(prefix: "Vault", for: self).root, textSize: 16, colorsEnabled: true, paletteHexByName: [:],
                                                 drawingVersion: 0, resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        show(EditedTable(note: note, environment: environment, editor: editor), width: 500)
        XCTAssertNil(rows, "Sixty rows with the header are made at once.")
        try await waitUntilLaidOut("the table is laid out") { editor.layout?.numberOfRows == 60 }

        editor.beginEditing(TableCellPosition(row: 3, column: 1))
        var field: TableCellMacTextField?
        try await waitUntilLaidOut("the cell's field has the keyboard") {
            field = self.first(TableCellMacTextField.self)
            return field?.currentEditor() != nil
        }
        var fieldEditor = try XCTUnwrap(field?.currentEditor() as? NSTextView)
        fieldEditor.setSelectedRange(NSRange(location: 0, length: 0))
        fieldEditor.insertText("typed ", replacementRange: fieldEditor.selectedRange())

        var caret = 6

        // Another app adds rows below, and takes them away again.
        for (rowCount, isBig) in [(62, true), (59, false)] {
            let cells = note.text.components(separatedBy: "\n").prefix(61).filter { line in !line.isEmpty }
            note.text = (cells + (60..<(rowCount + 1)).map { row in "| \(row) | words of row \(row) |" }.prefix(max(rowCount - 59, 0))).joined(separator: "\n") + "\n"
            viewUpdates()
            try await waitUntilLaidOut("the table has \(rowCount) rows") { editor.layout?.numberOfRows == rowCount + 1 && (self.rows != nil) == isBig }
            XCTAssertEqual(editor.editingCell, TableCellPosition(row: 3, column: 1))
            XCTAssertTrue(editor.draftText.hasPrefix("typed "), editor.draftText)
            try await waitUntilLaidOut("the field has the keyboard again") { self.first(TableCellMacTextField.self)?.currentEditor() != nil }
            fieldEditor = try XCTUnwrap(first(TableCellMacTextField.self)?.currentEditor() as? NSTextView)
            XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: caret, length: 0), "The next letter goes where the last one went.")
            fieldEditor.insertText("more ", replacementRange: fieldEditor.selectedRange())
            caret += 5
        }
        editor.endEditing()
        XCTAssertTrue(note.text.contains("| typed more more words of row 3 |"), note.text)
    }
}
