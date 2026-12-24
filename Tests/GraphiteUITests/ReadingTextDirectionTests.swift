/**
 * File: ReadingTextDirectionTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The reading view puts each block on the side its first letter is read from, with its marker, its bar, its
 *              icon and its chevron, and what is selected, tapped and highlighted there is where the words are drawn
 *              (Textual patch 64).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import SwiftUI
import GraphiteCore
@testable import GraphiteUI
@testable import Textual

@MainActor
final class ReadingTextDirectionTests: XCTestCase {
    private enum Side { case left, right }

    /// Keeps the layouts the drawn texts are selected with.
    private final class LayoutReceiver {
        var layoutCollection: (any TextLayoutCollection)?

        func receive(_ layoutCollection: any TextLayoutCollection) -> Color {
            (layoutCollection as? LiveTextLayoutCollection)?.resolvePlaces()
            self.layoutCollection = layoutCollection
            return .clear
        }
    }

    private let width: CGFloat = 500
    /// The room beside the text, where a heading's chevron stands.
    private let margin: CGFloat = 40
    private let root = URL(fileURLWithPath: "/vault", isDirectory: true)

    private func text(_ markdown: String) -> ObsidianMarkdownText {
        ObsidianMarkdownText(markdown: ReadingBlockText.readingText(markdown, colorsEnabled: false, paletteHexByName: [:], usesStrictLineBreaks: false), root: root, textSize: 16, navigate: { _, _ in }, scrollToHeading: { _ in })
    }

    private func blocks(_ blocks: [RenderedBlock], folding: ReadingFolding? = nil) -> ReadingBlocksView {
        ReadingBlocksView(blocks: blocks, root: root, textSize: 16, navigate: { _, _ in }, scrollToHeading: { _ in }, openPDF: { _, _ in },
                          updateProperties: nil, folding: folding)
    }

    private func layouts(of view: some View) throws -> any TextLayoutCollection {
        let receiver = LayoutReceiver()
        let hostingView = NSHostingView(rootView: view.overlayTextLayoutCollection { layoutCollection in receiver.receive(layoutCollection) }
            .padding(.horizontal, margin).frame(width: width, alignment: .leading))
        hostingView.frame = CGRect(x: 0, y: 0, width: width, height: 900)
        hostingView.layoutSubtreeIfNeeded()
        return try XCTUnwrap(receiver.layoutCollection)
    }

    /// The horizontal extent of the pixels `isInk` tells, of the view drawn on white paper as the PDF of a note draws it.
    private func inkExtent(of view: some View, where isInk: (NSColor) -> Bool) async throws -> ClosedRange<CGFloat> {
        let renderer = ImageRenderer(content: VStack(alignment: .leading, spacing: 12) { view }
            .printedNoteEnvironment(NotePDFAppearance(typography: .standard, codeColorTheme: .obsidian, accent: .blue), layoutWidth: width - 2 * margin)
            .padding(.horizontal, margin).frame(width: width, alignment: .leading).background(.white))
        // Textual's texts are parsed in the first drawing and drawn in the next.
        for _ in 0..<3 {
            _ = renderer.cgImage
            await Task.yield()
        }
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        let columns = (0..<bitmap.pixelsWide).filter { column in
            (0..<bitmap.pixelsHigh).contains { row in bitmap.colorAt(x: column, y: row).map(isInk) ?? false }
        }
        return CGFloat(try XCTUnwrap(columns.first))...CGFloat(try XCTUnwrap(columns.last))
    }

    private func isDark(_ color: NSColor) -> Bool {
        color.usingColorSpace(.deviceRGB).map { color in 0.3 * color.redComponent + 0.6 * color.greenComponent + 0.1 * color.blueComponent < 0.7 } ?? false
    }

    /// The place of `word` in the layout of `layoutCollection` that holds it.
    private func range(of word: String, in layoutCollection: any TextLayoutCollection) throws -> Textual.TextRange {
        let wordRanges = layoutCollection.layouts.map { layout in (layout.attributedString.string as NSString).range(of: word) }
        let layoutIndex = try XCTUnwrap(wordRanges.firstIndex { wordRange in wordRange.location != NSNotFound }, "No text holds \(word)")
        let start = try XCTUnwrap(layoutCollection.position(at: layoutIndex, localCharacterIndex: wordRanges[layoutIndex].location))
        let end = try XCTUnwrap(layoutCollection.position(at: layoutIndex, localCharacterIndex: NSMaxRange(wordRanges[layoutIndex])))
        return Textual.TextRange(start: start, end: end)
    }

    private func frame(of word: String, in layoutCollection: any TextLayoutCollection) throws -> CGRect {
        let wordFrame = layoutCollection.selectionRects(for: try range(of: word, in: layoutCollection)).map(\.rect).reduce(CGRect.null) { union, rect in union.union(rect) }
        XCTAssertFalse(wordFrame.isNull, word)
        return wordFrame
    }

    /// Formulas in the text's color are one shape drawn over the text (Textual patch 61), which SwiftUI mirrors in a text that
    /// runs from right to left unless it is placed from the left.
    func testAFormulaStandsInItsRoomAtTheEndOfALineFromRightToLeft() async throws {
        func extent(_ formula: String) async throws -> ClosedRange<CGFloat> {
            try await inkExtent(of: text("القيمة هنا هي $\(formula)$"), where: isDark)
        }
        let plain = try await extent("\\frac{a+b}{c}"), alone = try await extent("\\textcolor{black}{\\frac{a+b}{c}}")
        let nothing = try await extent("\\phantom{\\frac{a+b}{c}}")
        XCTAssertLessThan(alone.lowerBound, nothing.lowerBound - 10, "The formula ends the line, at its left.")
        XCTAssertEqual(plain.lowerBound, alone.lowerBound, accuracy: 1.5, "Drawn as a shape it stands where it does as a view.")
        XCTAssertEqual(plain.upperBound, alone.upperBound, accuracy: 1.5)
    }

    /// SwiftUI tells no width for a text from right to left with an empty line, and a table that wide ended the app.
    func testACellWithAnEmptyLineInATableFromRightToLeftIsShown() throws {
        for cell in ["<br>", "أحمد<br><br>أحمد"] {
            let layoutCollection = try layouts(of: text("| الاسم |\n|---|\n| \(cell) |\n\nبعده"))
            XCTAssertGreaterThan(try frame(of: "الاسم", in: layoutCollection).minX, width / 2, cell)
            XCTAssertGreaterThan(try frame(of: "بعده", in: layoutCollection).minX, width / 2, cell)
        }
    }

    /// Two spaces between words made an empty line in the copy of a cell that tells how narrow its column can be.
    func testAColumnOfATableFromRightToLeftWrapsWhereWordsHaveTwoSpacesBetweenThem() throws {
        let words = (1...30).map { number in "word\(number)" }
        let layoutCollection = try layouts(of: text("| الاسم |\n|---|\n| first  \(words.joined(separator: " ")) |"))
        let first = try frame(of: "first", in: layoutCollection), last = try frame(of: "word30", in: layoutCollection)
        XCTAssertGreaterThan(last.minY, first.maxY - 1, "The words take more than one line.")
        // Alone in the note, the table tells places from its own edge, without the page's margin.
        XCTAssertGreaterThanOrEqual(min(first.minX, last.minX), 0)
        XCTAssertLessThanOrEqual(max(first.maxX, last.maxX), width - 2 * margin + 1, "The table is as wide as the page.")
    }

    // MARK: The side of a block

    func testEachBlockStandsOnTheSideOfItsFirstLetter() throws {
        let note = """
        ## عنوان

        ## Heading

        فقرة أولى

        Paragraph

        نص **أول**
        translated
        سطر

        - عنصر
        \t- متداخل
        - item

        1. رقم

        - [x] مهمة
        - [ ] task

        > اقتباس

        > quoted

        123

        $$x = 1$$
        """
        let layoutCollection = try layouts(of: text(note))
        let sides: [(String, Side)] = [("عنوان", .right), ("Heading", .left), ("فقرة", .right), ("Paragraph", .left), ("أول", .right), ("translated", .left),
                                       ("سطر", .right), ("عنصر", .right), ("متداخل", .right), ("item", .left), ("رقم", .right), ("مهمة", .right), ("task", .left),
                                       ("اقتباس", .right), ("quoted", .left), ("123", .left)]
        for (word, side) in sides {
            let wordFrame = try frame(of: word, in: layoutCollection)
            XCTAssertEqual(wordFrame.midX > width / 2 ? Side.right : .left, side, "\(word) at \(wordFrame)")
        }
        XCTAssertLessThan(try frame(of: "متداخل", in: layoutCollection).maxX, try frame(of: "عنصر", in: layoutCollection).maxX - 10, "A nested list is set in from the right.")
        XCTAssertLessThan(try frame(of: "عنصر", in: layoutCollection).maxX, try frame(of: "فقرة", in: layoutCollection).maxX - 10, "Its marker stands at its right.")
    }

    /// Without letters that run from right to left no block is given a direction, and none is looked for.
    func testANoteFromLeftToRightIsLeftAsItWas() throws {
        XCTAssertFalse(FirstLetterDirection.mayRunFromRightToLeft("Naïve café, ελληνικά и русский, “quotes” — 1 × 2"))
        XCTAssertTrue(FirstLetterDirection.mayRunFromRightToLeft("a שלום"))
        XCTAssertTrue(FirstLetterDirection.mayRunFromRightToLeft("a مرحبا"))
        XCTAssertEqual(FirstLetterDirection(of: "12. (سلام) hello"), .rightToLeft)
        XCTAssertEqual(FirstLetterDirection(of: "🙂 é سلام"), .leftToRight)
        XCTAssertNil(FirstLetterDirection(of: "12 + 3 = 15"))
        let layoutCollection = try layouts(of: text("Short\n\n- item"))
        XCTAssertEqual(try frame(of: "Short", in: layoutCollection).minX, 0, accuracy: 0.5)
        XCTAssertLessThan(try XCTUnwrap(layoutCollection.layouts.first).frame.width, 60, "A short paragraph stays as wide as its words.")
    }

    /// Obsidian's "Right-to-left" setting: it decides for what has no letter, and what has one keeps its own side.
    func testAVaultFromRightToLeftPutsBlocksWithoutLettersAtTheRight() throws {
        let layoutCollection = try layouts(of: text("## 2026\n\n123\n\n- 456\n\n> 789\n\nParagraph\n\nفقرة").laidOutFromTheRight(true))
        for word in ["2026", "123", "456", "789", "فقرة"] { XCTAssertGreaterThan(try frame(of: word, in: layoutCollection).midX, width / 2, word) }
        XCTAssertLessThan(try frame(of: "Paragraph", in: layoutCollection).midX, width / 2)
    }

    // MARK: What is hit

    func testALinkAndAHighlightAreWhereTheirWordsAreDrawn() async throws {
        let note = "نص مع [رابط](https://example.com) وكلمة ==مميزة== هنا"
        let layoutCollection = try layouts(of: text(note))
        let linkFrame = try frame(of: "رابط", in: layoutCollection)
        XCTAssertEqual(layoutCollection.url(for: CGPoint(x: linkFrame.midX, y: linkFrame.midY))?.absoluteString, "https://example.com")
        XCTAssertNil(layoutCollection.url(for: CGPoint(x: linkFrame.maxX + 20, y: linkFrame.midY)))
        XCTAssertNil(layoutCollection.url(for: CGPoint(x: linkFrame.minX - 20, y: linkFrame.midY)))

        let highlightExtent = try await inkExtent(of: text(note)) { color in
            color.usingColorSpace(.deviceRGB).map { color in color.redComponent > 0.9 && color.blueComponent < 0.8 } ?? false
        }
        let markedFrame = try frame(of: "مميزة", in: layoutCollection).offsetBy(dx: margin, dy: 0)
        XCTAssertEqual(highlightExtent.lowerBound, markedFrame.minX, accuracy: 4)
        XCTAssertEqual(highlightExtent.upperBound, markedFrame.maxX, accuracy: 4)
    }

    /// The down arrow with Shift went to a letter further along in a text set in, or on the other side, from the one it left.
    func testAnExtendedSelectionKeepsItsPlaceAcrossAnIndentation() throws {
        let layoutCollection = try layouts(of: text("abcdefghijklmnopqrstuvwxyz\n\n> > > abcdefghijklmnopqrstuvwxyz"))
        let start = try range(of: "k", in: layoutCollection).start
        let below = try XCTUnwrap(layoutCollection.positionBelow(start, anchor: start))
        XCTAssertEqual(below.indexPath.layout, 1)
        XCTAssertEqual(layoutCollection.caretRect(for: below).midX, layoutCollection.caretRect(for: start).midX, accuracy: 12)
        let above = try XCTUnwrap(layoutCollection.positionAbove(below, anchor: below))
        XCTAssertEqual(layoutCollection.caretRect(for: above).midX, layoutCollection.caretRect(for: below).midX, accuracy: 12)
    }

    // MARK: Tables

    func testATableRunsAsItsFirstCellAndEachCellAsItsOwnText() throws {
        let layoutCollection = try layouts(of: text("| الاسم الكامل | Notes |\n|---|---|\n| أحمد | a |"))
        XCTAssertGreaterThan(try frame(of: "الاسم", in: layoutCollection).minX, try frame(of: "Notes", in: layoutCollection).maxX, "The first column is the rightmost.")
        XCTAssertGreaterThan(try frame(of: "الاسم", in: layoutCollection).maxX, width - 2 * margin - 20, "The table is at the right.")
        XCTAssertEqual(try frame(of: "a", in: layoutCollection).minX, try frame(of: "Notes", in: layoutCollection).minX, accuracy: 1)
        XCTAssertEqual(try frame(of: "أحمد", in: layoutCollection).maxX, try frame(of: "الاسم", in: layoutCollection).maxX, accuracy: 1)

        let columnAtTheRight = try layouts(of: text("| الاسم | العدد الكلي |\n|---|--:|\n| أحمد | سبعة |\n| سارة | seven |"))
        for word in ["سبعة", "seven"] {
            XCTAssertEqual(try frame(of: word, in: columnAtTheRight).maxX, try frame(of: "العدد الكلي", in: columnAtTheRight).maxX, accuracy: 1, "\(word) in a column set to the right")
        }

        func cell(_ row: Int, _ column: Int, _ left: CGFloat) -> (StructuredText.TableCell.Identifier, CGRect) {
            (.init(row: row, column: column), CGRect(x: left, y: CGFloat(row) * 31, width: 50, height: 30))
        }
        let reversed = StructuredText.TableLayout(Dictionary(uniqueKeysWithValues: [cell(0, 0, 102), cell(0, 1, 51), cell(0, 2, 0)]))
        let forward = StructuredText.TableLayout(Dictionary(uniqueKeysWithValues: [cell(0, 0, 0), cell(0, 1, 51), cell(0, 2, 102)]))
        XCTAssertEqual(Set(reversed.verticalDividers().map(\.minX)), [50, 101], "Its lines are drawn between the columns.")
        XCTAssertEqual(forward.verticalDividers().map(\.minX), [50, 101])
        XCTAssertTrue(reversed.runsRightToLeft)
        XCTAssertFalse(forward.runsRightToLeft)
    }

    // MARK: What Graphite draws around a text

    /// The chevron of a folded section, a callout's icon and a footnote's number stand before the text they belong to.
    func testChevronIconAndNumberStandBeforeTheText() async throws {
        func headingExtent(_ heading: String) async throws -> ClosedRange<CGFloat> {
            let headingBlocks: [RenderedBlock] = [.heading(id: 1, level: 2, text: heading, anchor: nil), .markdown(id: 2, text: "text")]
            let view = blocks(headingBlocks, folding: ReadingFolding(foldedKeys: ["key"]) { _ in })
                .environment(\.readingFoldKeys, ReadingFoldKeys(headingKeysByBlock: [headingBlocks[0].id: "key"]))
            return try await inkExtent(of: view, where: isDark)
        }
        let leftToRight = try await headingExtent("One"), rightToLeft = try await headingExtent("عنوان")
        XCTAssertLessThan(leftToRight.lowerBound, margin, "The chevron is in the margin before the heading.")
        XCTAssertLessThan(leftToRight.upperBound, width / 2)
        XCTAssertGreaterThan(rightToLeft.upperBound, width - margin)
        XCTAssertGreaterThan(rightToLeft.lowerBound, width / 2)

        func calloutExtent(_ title: String, body: String) async throws -> ClosedRange<CGFloat> {
            try await inkExtent(of: blocks([.callout(id: 3, type: "note", title: title, folding: .collapsed, body: [.markdown(id: 2, text: body)])]), where: isDark)
        }
        let leftCallout = try await calloutExtent("Title", body: "نص")
        XCTAssertLessThan(leftCallout.upperBound, width / 2, "Its title decides.")
        let rightCallout = try await calloutExtent("عنوان", body: "text")
        XCTAssertGreaterThan(rightCallout.lowerBound, width / 2)

        func footnoteExtent(_ note: String) async throws -> ClosedRange<CGFloat> {
            let footnotes: [RenderedBlock] = [.footnotes(id: 4, notes: [RenderedFootnote(number: 1, text: note)])]
            return try await inkExtent(of: blocks(footnotes), where: isDark)
        }
        let leftFootnote = try await footnoteExtent("note")
        XCTAssertLessThan(leftFootnote.upperBound, width / 2)
        let rightFootnote = try await footnoteExtent("حاشية")
        XCTAssertGreaterThan(rightFootnote.lowerBound, width / 2)
    }
}
#endif
