/**
 * File: BigTableRowsTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A table of many rows has views only for the rows near its visible part (Textual patch 67), and is laid out,
 *              copied and edited as one that has them all.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 26/12/2026
 */

import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI
@testable import Textual

@MainActor
final class BigTableRowsTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.contentView = nil
        window = nil
        try await super.tearDown()
    }

    // MARK: The tables

    /// Three columns: a number, a text that wraps in a narrow note, and a cell with a style, a link or a formula in some rows.
    private static func markdown(rows: Int, linePrefix: String = "") -> String {
        let materials = ["copper", "silicon dioxide", "gallium arsenide on sapphire", "tin"]
        let lines = (1...rows).map { row in
            let remark = switch row % 5 {
            case 0: "**bold** and `code`"
            case 1: "see [the page](https://example.com/\(row))"
            case 2: "is $x_{\(row)}^2$"
            case 3: ""
            default: "plain \(row)"
            }
            return "| \(row) | \(materials[row % materials.count]) \(row) | \(remark) |"
        }
        return (["| Number | Material of the layer | Remark |", "| ---: | --- | :---: |"] + lines).map { line in linePrefix + line }.joined(separator: "\n") + "\n"
    }

    /// What a test learns of a shown table: its layout and the texts it can select.
    private final class Recorder {
        var layout: StructuredText.TableLayout?
        var texts: (any TextLayoutCollection)?
        /// The rows whose cells were styled, in order.
        var styledRows: [Int] = []
    }

    private struct RecordingCellStyle: StructuredText.TableCellStyle {
        let recorder: Recorder

        func makeBody(configuration: Configuration) -> some View {
            let _ = recorder.styledRows.append(configuration.row)
            ObsidianTableCellStyle().makeBody(configuration: configuration)
        }
    }

    @Observable
    final class ShownMarkdown {
        var text: String

        init(_ text: String) { self.text = text }
    }

    private struct ShownTable: View {
        let markdown: ShownMarkdown
        let recorder: Recorder
        /// Makes every row at once, as a table of few rows does.
        let isWhole: Bool

        var body: some View {
            StructuredText(markdown: markdown.text, syntaxExtensions: [.math])
                .overlayPreferenceValue(StructuredText.TableCell.BoundsKey.self) { bounds in
                    GeometryReader { geometry in
                        let _ = recorder.layout = StructuredText.TableLayout(bounds, geometry: geometry)
                        Color.clear
                    }
                }
                .overlayTextLayoutCollection { layoutCollection in
                    let _ = (layoutCollection as? LiveTextLayoutCollection)?.resolvePlaces()
                    let _ = recorder.texts = layoutCollection
                    Color.clear
                }
                .textual.tableStyle(ObsidianTableStyle())
                .textual.tableCellStyle(RecordingCellStyle(recorder: recorder))
                .textual.textSelection(.enabled)
                .textual.tableRowsOnDemand(!isWhole)
        }
    }

    // MARK: Showing them

    private var scrollView: NSScrollView? { window.flatMap { window in window.contentView.flatMap { content in Self.first(NSScrollView.self, in: content) } } }
    private var tableArea: StructuredText.TableVisibleAreaView? {
        window?.contentView.flatMap { content in Self.first(StructuredText.TableVisibleAreaView.self, in: content) }
    }

    private static func first<Wanted: NSView>(_: Wanted.Type, in view: NSView) -> Wanted? {
        if let wanted = view as? Wanted { return wanted }
        return view.subviews.lazy.compactMap { subview in first(Wanted.self, in: subview) }.first
    }

    /// `content` in a scroll view, in a window 600 points high that is never on screen.
    private func show(_ content: some View, width: CGFloat = 500) {
        let host = NSHostingView(rootView: AnyView(ScrollView { content.frame(width: width, alignment: .leading) }.frame(width: width, height: 600)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 600), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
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

    private func scroll(to verticalPosition: CGFloat) throws {
        let scrollView = try XCTUnwrap(scrollView)
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: verticalPosition))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func layout(of markdown: String, width: CGFloat, isWhole: Bool) throws -> StructuredText.TableLayout {
        let recorder = Recorder()
        show(ShownTable(markdown: ShownMarkdown(markdown), recorder: recorder, isWhole: isWhole), width: width)
        XCTAssertEqual(tableArea == nil, isWhole, "The table makes its rows another way than the test means.")
        return try XCTUnwrap(recorder.layout)
    }

    // MARK: The rows with views

    func testOnlyTheRowsNearTheVisiblePartHaveViewsAndTheTableKeepsItsSize() async throws {
        let recorder = Recorder()
        show(ShownTable(markdown: ShownMarkdown(Self.markdown(rows: 800)), recorder: recorder, isWhole: false))
        let rows = try XCTUnwrap(tableArea).rows
        try await waitUntilLaidOut("the table knows what can be seen of it") { rows.builtRows.lowerBound == 0 && rows.builtRows.count > 20 }
        let size = try XCTUnwrap(recorder.layout).bounds.size
        let documentHeight = try XCTUnwrap(scrollView?.documentView).frame.height
        XCTAssertEqual(recorder.layout?.numberOfRows, 801)
        XCTAssertLessThan(rows.builtRows.count, 80, "Only the rows around the 600 points that can be seen.")
        XCTAssertLessThan(Set(recorder.styledRows).count, 80)

        for fraction in [0.5, 1] {
            let offset = (documentHeight - 600) * fraction
            try scroll(to: offset)
            try await waitUntilLaidOut("the rows \(fraction) down are made") {
                let visible = rows.placed.map { placed in placed.rows(from: offset + 1, to: offset + 599) }
                return visible.map { visible in rows.builtRows.lowerBound <= visible.lowerBound && rows.builtRows.upperBound >= visible.upperBound } ?? false
            }
            XCTAssertFalse(rows.builtRows.contains(5), "The rows far above are let go.")
            XCTAssertLessThan(rows.builtRows.count, 100)
            XCTAssertEqual(try XCTUnwrap(recorder.layout).bounds.size, size, "Nothing changes its size as the table scrolls.")
            XCTAssertEqual(scrollView?.documentView?.frame.height, documentHeight)
            XCTAssertEqual(try XCTUnwrap(scrollView).contentView.bounds.minY, offset, accuracy: 1, "The note stays where it was scrolled to.")
        }
        XCTAssertTrue(rows.builtRows.contains(800))
        XCTAssertEqual(rows.correctionCount, 0, "The rows are as high as they were measured.")
        XCTAssertLessThan(Set(recorder.styledRows).count, 300, "A jump makes none of the rows it goes over.")
    }

    /// Without a turn of the main thread in between, in which the platform view behind the table tells what can be seen.
    func testTheFirstPictureHasEveryRowThatCanBeSeenAndFewOthers() throws {
        for heightAbove in [0.0, 570] {
            let recorder = Recorder()
            show(VStack(spacing: 0) {
                Color.clear.frame(height: heightAbove)
                ShownTable(markdown: ShownMarkdown(Self.markdown(rows: 800)), recorder: recorder, isWhole: false)
            })
            let rows = try XCTUnwrap(tableArea).rows
            let visible = try XCTUnwrap(rows.placed).rows(from: 0, to: 600 - heightAbove)
            XCTAssertTrue(Set(visible).isSubset(of: recorder.styledRows), "The rows \(visible) can be seen, and \(rows.builtRows) are made.")
            XCTAssertLessThan(rows.builtRows.count, visible.count + 24, "Only the rows near them are made.")
        }
    }

    func testATableWhosePartOnScreenIsNotToldMakesAScreenful() throws {
        let recorder = Recorder()
        let host = NSHostingView(rootView: ShownTable(markdown: ShownMarkdown(Self.markdown(rows: 800)), recorder: recorder, isWhole: false).frame(width: 500))
        host.frame = NSRect(x: 0, y: 0, width: 500, height: 600)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(try XCTUnwrap(Self.first(StructuredText.TableVisibleAreaView.self, in: host)).rows.builtRows, 0..<30)
    }

    /// The table of `markdown` in a view so high that all of it shows, in no window, so that no platform view tells what can be
    /// seen: SwiftUI tells the same of a table it makes again while the text scrolls.
    private func rowsOfATableToldThatAllOfItShows(_ markdown: String) throws -> StructuredText.TableRows {
        let table = ShownTable(markdown: ShownMarkdown(markdown), recorder: Recorder(), isWhole: false)
        let host = NSHostingView(rootView: ScrollView { table.frame(width: 500, alignment: .leading) }.frame(width: 500, height: 20_000))
        host.frame = NSRect(x: 0, y: 0, width: 500, height: 20_000)
        host.layoutSubtreeIfNeeded()
        return try XCTUnwrap(Self.first(StructuredText.TableVisibleAreaView.self, in: host)).rows
    }

    func testATableToldThatAllOfItShowsMakesAScreenful() throws {
        XCTAssertEqual(try rowsOfATableToldThatAllOfItShows(Self.markdown(rows: 103)).builtRows, 0..<30)
    }

    func testATableInThePlaceOfOneStillThereMakesTheRowsThatOneHas() async throws {
        let markdown = Self.markdown(rows: 217)
        show(ShownTable(markdown: ShownMarkdown(markdown), recorder: Recorder(), isWhole: false))
        let before = try XCTUnwrap(tableArea).rows
        try scroll(to: 3_000)
        try await waitUntilLaidOut("the first rows are let go") { before.builtRows.lowerBound > 30 }
        XCTAssertEqual(try rowsOfATableToldThatAllOfItShows(markdown).builtRows, before.builtRows)
    }

    func testATableMadeAgainIsNotMeasuredAgain() throws {
        let markdown = Self.markdown(rows: 211)
        show(ShownTable(markdown: ShownMarkdown(markdown), recorder: Recorder(), isWhole: false))
        let first = try XCTUnwrap(tableArea).rows
        XCTAssertGreaterThan(first.measuredCellCount, 400)
        show(ShownTable(markdown: ShownMarkdown(markdown), recorder: Recorder(), isWhole: false))
        let second = try XCTUnwrap(tableArea).rows
        XCTAssertFalse(first === second)
        XCTAssertEqual(second.measuredCellCount, 0)
        XCTAssertEqual(second.placed?.size, first.placed?.size)
    }

    /// The widths depend on every cell, and the heights on the widths.
    func testColumnsAndRowsLieAsInATableWithAllItsViews() throws {
        let markdown = Self.markdown(rows: 120)
        for width: CGFloat in [180, 260, 420, 700] {
            let whole = try layout(of: markdown, width: width, isWhole: true)
            let onDemand = try layout(of: markdown, width: width, isWhole: false)
            XCTAssertEqual(onDemand.numberOfRows, whole.numberOfRows)
            XCTAssertEqual(onDemand.numberOfColumns, whole.numberOfColumns)
            for column in whole.columnIndices {
                XCTAssertEqual(onDemand.columnBounds(column).minX, whole.columnBounds(column).minX, accuracy: 1, "column \(column) at \(width) points")
                XCTAssertEqual(onDemand.columnBounds(column).width, whole.columnBounds(column).width, accuracy: 1, "column \(column) at \(width) points")
            }
            for row in whole.rowIndices {
                XCTAssertEqual(onDemand.rowBounds(row).minY, whole.rowBounds(row).minY, accuracy: 1, "row \(row) at \(width) points")
                XCTAssertEqual(onDemand.rowBounds(row).height, whole.rowBounds(row).height, accuracy: 1, "row \(row) at \(width) points")
            }
        }
    }

    func testATableFromRightToLeftLiesAsInATableWithAllItsViews() throws {
        let markdown = "| الاسم | العدد |\n| --- | --- |\n" + (1...90).map { row in "| أحمد \(row) | \(row) |\n" }.joined()
        let whole = try layout(of: markdown, width: 400, isWhole: true)
        let onDemand = try layout(of: markdown, width: 400, isWhole: false)
        XCTAssertTrue(onDemand.runsRightToLeft)
        for column in whole.columnIndices {
            XCTAssertEqual(onDemand.columnBounds(column).minX, whole.columnBounds(column).minX, accuracy: 1)
            XCTAssertEqual(onDemand.columnBounds(column).width, whole.columnBounds(column).width, accuracy: 1)
        }
    }

    func testATableOfFewRowsAndOneThatIsPrintedHaveAllTheirViews() throws {
        let few = Recorder()
        show(ShownTable(markdown: ShownMarkdown(Self.markdown(rows: 40)), recorder: few, isWhole: false))
        XCTAssertNil(tableArea)
        XCTAssertEqual(Set(few.styledRows).count, 41)

        let printed = ObsidianMarkdownText(markdown: Self.markdown(rows: 90), root: URL(filePath: "/Vault"), textSize: 16, navigate: { _, _ in }, scrollToHeading: { _ in })
        show(printed.environment(\.readingIsPrinted, true))
        XCTAssertNil(tableArea, "A page of paper is not scrolled: every row has to be there.")
        show(printed)
        XCTAssertNotNil(tableArea)
    }

    /// The table inside a list's item, which is laid out by other views.
    func testATableInAListItemMakesItsRowsOnDemand() async throws {
        let recorder = Recorder()
        show(ShownTable(markdown: ShownMarkdown("- An item\n\n" + Self.markdown(rows: 300, linePrefix: "  ") + "\n- Another\n"), recorder: recorder, isWhole: false))
        let rows = try XCTUnwrap(tableArea).rows
        let height = try XCTUnwrap(scrollView?.documentView).frame.height
        try scroll(to: height - 600)
        try await waitUntilLaidOut("the last row is made") { rows.builtRows.contains(300) }
        XCTAssertLessThan(rows.builtRows.count, 100)
        XCTAssertEqual(scrollView?.documentView?.frame.height, height)
    }

    // MARK: Its text

    private func textOfAll(_ layoutCollection: any TextLayoutCollection) -> NSAttributedString {
        layoutCollection.attributedText(in: TextRange(start: layoutCollection.startPosition, end: layoutCollection.endPosition))
    }

    func testACopyHasTheRowsWithoutViews() async throws {
        let markdown = "Before\n\n" + Self.markdown(rows: 150) + "\nAfter\n"
        let whole = Recorder(), onDemand = Recorder()
        show(ShownTable(markdown: ShownMarkdown(markdown), recorder: whole, isWhole: true))
        let wholeText = textOfAll(try XCTUnwrap(whole.texts))
        show(ShownTable(markdown: ShownMarkdown(markdown), recorder: onDemand, isWhole: false))
        let rows = try XCTUnwrap(tableArea).rows
        XCTAssertLessThan(rows.builtRows.count, 80)
        let texts = try XCTUnwrap(onDemand.texts)
        XCTAssertEqual(texts.layouts.count, whole.texts?.layouts.count)
        XCTAssertEqual(textOfAll(texts).string, wholeText.string)
        XCTAssertEqual(Formatter(textOfAll(texts)).plainText(), Formatter(wholeText).plainText())
        XCTAssertEqual(Formatter(textOfAll(texts)).html(), Formatter(wholeText).html())

        // The same texts keep their numbers when other rows are drawn, so a selection stays on them.
        try scroll(to: try XCTUnwrap(scrollView?.documentView).frame.height - 600)
        try await waitUntilLaidOut("the last row is made and the first are let go") { rows.builtRows.contains(150) && !rows.builtRows.contains(5) }
        XCTAssertEqual(textOfAll(try XCTUnwrap(onDemand.texts)).string, wholeText.string)
        XCTAssertEqual(onDemand.texts?.layouts.map(\.attributedString.string), whole.texts?.layouts.map(\.attributedString.string))
    }

    func testASelectionOfARowStaysOnItWhenItsViewsAreLetGoAndMadeAgain() async throws {
        let recorder = Recorder()
        show(ShownTable(markdown: ShownMarkdown(Self.markdown(rows: 200)), recorder: recorder, isWhole: false))
        let rows = try XCTUnwrap(tableArea).rows
        let firstTexts = try XCTUnwrap(recorder.texts)
        let selected = try XCTUnwrap(firstTexts.layouts.firstIndex { text in text.attributedString.string == "plain 4" })
        let model = TextSelectionModel(layoutCollection: firstTexts)
        model.selectedRange = TextRange(start: try XCTUnwrap(firstTexts.position(at: selected, localCharacterIndex: 2)),
                                        end: try XCTUnwrap(firstTexts.position(at: selected + 2, localCharacterIndex: 3)))
        let copied = model.text(in: try XCTUnwrap(model.selectedRange))
        XCTAssertTrue(copied.hasPrefix("ain 4"), copied)

        for (offset, isDrawn) in [(3_000.0, false), (0, true)] {
            try scroll(to: offset)
            try await waitUntilLaidOut("the selected row is \(isDrawn ? "made" : "let go")") { rows.builtRows.contains(4) == isDrawn }
            model.setLayoutCollection(try XCTUnwrap(recorder.texts))
            XCTAssertEqual(model.text(in: try XCTUnwrap(model.selectedRange)), copied)
        }
    }

    /// Among Arabic words the drawn text has marks around a formula in pieces, which the text of a cell without views lacked: a
    /// selection moved by a letter or two each time its row went out of sight and came back.
    func testASelectionBesideAFormulaAmongArabicWordsKeepsItsLetters() async throws {
        let recorder = Recorder()
        let cells = ["عربي $x^2 + 1 = y$ كلمة أخرى", "$x^2 + 1 = y$"]
        show(ShownTable(markdown: ShownMarkdown("| أحمد | ب |\n| --- | --- |\n" + (1...200).map { _ in "| \(cells[0]) | \(cells[1]) |\n" }.joined()), recorder: recorder, isWhole: false))
        let rows = try XCTUnwrap(tableArea).rows
        let firstTexts = try XCTUnwrap(recorder.texts)
        let selected = 2 * 5
        let length = firstTexts.layouts[selected].attributedString.length
        let model = TextSelectionModel(layoutCollection: firstTexts)
        model.selectedRange = TextRange(start: try XCTUnwrap(firstTexts.position(at: selected, localCharacterIndex: length - 9)),
                                        end: try XCTUnwrap(firstTexts.position(at: selected + 1, localCharacterIndex: firstTexts.layouts[selected + 1].attributedString.length)))
        let copied = model.text(in: try XCTUnwrap(model.selectedRange))
        XCTAssertTrue(copied.hasPrefix("كلمة أخرى"), copied)
        for (offset, isDrawn) in [(3_000.0, false), (0, true)] {
            try scroll(to: offset)
            try await waitUntilLaidOut("the selected row is \(isDrawn ? "made" : "let go")") { rows.builtRows.contains(5) == isDrawn }
            model.setLayoutCollection(try XCTUnwrap(recorder.texts))
            XCTAssertEqual(model.text(in: try XCTUnwrap(model.selectedRange)), copied)
        }
    }

    func testALinkFarDownIsFoundUnderThePointer() async throws {
        let recorder = Recorder()
        show(ShownTable(markdown: ShownMarkdown(Self.markdown(rows: 200)), recorder: recorder, isWhole: false))
        let rows = try XCTUnwrap(tableArea).rows
        try scroll(to: try XCTUnwrap(scrollView?.documentView).frame.height - 600)
        try await waitUntilLaidOut("the last row is made") { rows.builtRows.contains(200) }
        let texts = try XCTUnwrap(recorder.texts)
        let link = try XCTUnwrap(texts.drawnLayouts.first { text in text.attributedString.string == "see the page" && text.frame.minY > 1_000 })
        let url = try XCTUnwrap(texts.url(for: CGPoint(x: link.frame.maxX - 4, y: link.frame.midY)))
        let row = try XCTUnwrap(Int(url.lastPathComponent))
        XCTAssertTrue(try XCTUnwrap(recorder.layout).rowBounds(row).contains(CGPoint(x: link.frame.midX, y: link.frame.midY)), "row \(row)")
    }

    // MARK: Its changes

    func testAChangedCellStylesOnlyTheRowsWithViewsAgain() async throws {
        let recorder = Recorder(), markdown = ShownMarkdown(Self.markdown(rows: 600))
        show(ShownTable(markdown: markdown, recorder: recorder, isWhole: false))
        let rows = try XCTUnwrap(tableArea).rows
        try await waitUntilLaidOut("the table knows what can be seen of it") { rows.builtRows.count > 20 }
        let height = try XCTUnwrap(recorder.layout).bounds.height
        recorder.styledRows = []
        markdown.text = markdown.text.replacingOccurrences(of: "| plain 4 |", with: "| changed |")
        try await waitUntilLaidOut("the changed cell is drawn") { recorder.texts?.layouts.contains { text in text.attributedString.string == "changed" } == true }
        XCTAssertLessThan(Set(recorder.styledRows).subtracting([Int.max]).count, 80, "600 rows were made again.")
        XCTAssertEqual(try XCTUnwrap(recorder.layout).bounds.height, height, accuracy: 0.5)

        markdown.text += "| 601 | one more row | with a longer text |\n"
        try await waitUntilLaidOut("the new row has its place") { recorder.layout?.numberOfRows == 602 }
        XCTAssertGreaterThan(try XCTUnwrap(recorder.layout).bounds.height, height + 10)
        XCTAssertTrue(tableArea?.rows === rows, "The table was built anew.")
    }

    /// Live Preview's table with its editing layer, its editor given the table's source.
    private struct EditedTable: View {
        let markdown: ShownMarkdown
        let environment: LivePreviewEnvironment
        let editor: LivePreviewTableEditor

        var body: some View {
            RenderedMarkdownBlock(markdown: markdown.text, environment: environment)
                .environment(\.livePreviewTableEditor, editor)
                .coordinateSpace(.named(LivePreviewTableEditor.blockCoordinateSpaceName))
        }
    }

    private func showEditedTable(_ markdown: ShownMarkdown) throws -> LivePreviewTableEditor {
        let editor = LivePreviewTableEditor()
        func viewUpdates() {
            editor.update(source: markdown.text, textSize: 16, sourceEditing: RenderedBlockSourceEditing(replaceSource: { _, transform in
                markdown.text = transform(markdown.text) ?? markdown.text
                viewUpdates()
            }, setIsEditingInView: { _, _ in }))
        }
        viewUpdates()
        let environment = LivePreviewEnvironment(root: try TemporaryVault.make(prefix: "Vault", for: self).root, textSize: 16, colorsEnabled: true, paletteHexByName: [:],
                                                 drawingVersion: 0, resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        show(EditedTable(markdown: markdown, environment: environment, editor: editor))
        return editor
    }

    func testEditingGoesToARowWithoutViewsWhichIsKeptAndGrowsWithItsField() async throws {
        let markdown = ShownMarkdown(Self.markdown(rows: 300))
        let editor = try showEditedTable(markdown)
        let rows = try XCTUnwrap(tableArea).rows
        try await waitUntilLaidOut("the table is laid out") { editor.layout?.numberOfRows == 301 && !rows.builtRows.contains(200) }
        let rowHeight = try XCTUnwrap(editor.layout).rowBounds(204).height
        let tableHeight = try XCTUnwrap(editor.layout).bounds.height

        editor.beginEditing(TableCellPosition(row: 203, column: 2))
        editor.move(.next)
        XCTAssertEqual(editor.editingCell, TableCellPosition(row: 204, column: 0), "The cell after the last of a row is the next row's first.")
        editor.draftText = Array(repeating: "204", count: 40).joined(separator: " ")
        try await waitUntilLaidOut("the row grows with its field") { (editor.layout?.rowBounds(204).height ?? 0) > rowHeight + 30 }
        XCTAssertFalse(rows.builtRows.contains(204), "The row is out of sight, and has its views as it is edited.")
        let growth = try XCTUnwrap(editor.layout).rowBounds(204).height - rowHeight
        XCTAssertEqual(try XCTUnwrap(editor.layout).bounds.height, tableHeight + growth, accuracy: 2, "The rows below move by what it grew.")

        editor.draftText = "204"
        editor.endEditing()
        try await waitUntilLaidOut("the row has its own height again") { abs((editor.layout?.bounds.height ?? 0) - tableHeight) < 1 }
        XCTAssertEqual(markdown.text, Self.markdown(rows: 300))
    }

    func testRowsAreAddedMovedAndDeletedFarFromTheVisiblePart() async throws {
        let markdown = ShownMarkdown(Self.markdown(rows: 300))
        let editor = try showEditedTable(markdown)
        try await waitUntilLaidOut("the table is laid out") { editor.layout?.numberOfRows == 301 }
        editor.beginEditing(TableCellPosition(row: 250, column: 1))
        editor.perform(.addRowBelow)
        try await waitUntilLaidOut("the new row has its place") { editor.layout?.numberOfRows == 302 }
        editor.perform(.deleteRow)
        try await waitUntilLaidOut("the row is gone") { editor.layout?.numberOfRows == 301 }
        XCTAssertEqual(markdown.text, Self.markdown(rows: 300))
        editor.moveRow(250, to: 2)
        try await waitUntilLaidOut("the row lies among the first") { editor.layout?.numberOfRows == 301 }
        XCTAssertTrue(markdown.text.components(separatedBy: "\n")[3].hasPrefix("| 250 |"), markdown.text.prefix(300).description)
    }
}
