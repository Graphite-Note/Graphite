/**
 * File: ReadingSelectionTextTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: What a selection in the reading view takes and what a copy of it writes: text that runs from right to
 *              left, empty lines, tables with empty cells and formulas drawn in pieces (Textual patches 53 to 55 and 58).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import SwiftUI
import GraphiteCore
@testable import Textual

@MainActor
final class ReadingSelectionTextTests: XCTestCase {
    /// Keeps the layouts a hosted text is selected with.
    private final class LayoutReceiver {
        var layoutCollection: (any TextLayoutCollection)?

        func receive(_ layoutCollection: any TextLayoutCollection) -> Color {
            (layoutCollection as? LiveTextLayoutCollection)?.resolvePlaces()
            self.layoutCollection = layoutCollection
            return .clear
        }
    }

    private struct SelectableTexts: View {
        let texts: [String]
        let receiver: LayoutReceiver

        var body: some View {
            VStack(alignment: .leading) {
                ForEach(texts.indices, id: \.self) { index in Text(texts[index]).customAttribute(TextFragmentAttribute()) }
            }
            .overlayTextLayoutCollection { layoutCollection in
                receiver.receive(layoutCollection)
            }
        }
    }

    private func layouts(of texts: [String]) throws -> any TextLayoutCollection {
        let receiver = LayoutReceiver()
        let hostingView = NSHostingView(rootView: SelectableTexts(texts: texts, receiver: receiver).frame(width: 400, alignment: .leading))
        hostingView.frame = CGRect(x: 0, y: 0, width: 400, height: 400)
        hostingView.layoutSubtreeIfNeeded()
        return try XCTUnwrap(receiver.layoutCollection)
    }

    private func textOfAll(_ layoutCollection: any TextLayoutCollection) -> String {
        layoutCollection.attributedText(in: TextRange(start: layoutCollection.startPosition, end: layoutCollection.endPosition)).string
    }

    // MARK: The selected characters

    /// Nothing was selected and nothing copied in a paragraph of Arabic or Hebrew.
    func testTextFromRightToLeftIsSelectedAndCopied() throws {
        for text in ["שלום עולם", "مرحبا بالعالم", "שלום abc", "see שלום עולם"] {
            let layoutCollection = try layouts(of: [text])
            XCTAssertEqual(textOfAll(layoutCollection), text)
            let range = TextRange(start: layoutCollection.startPosition, end: layoutCollection.endPosition)
            let selectedWidth = layoutCollection.selectionRects(for: range).map(\.rect.width).reduce(0, +)
            XCTAssertEqual(selectedWidth, try XCTUnwrap(layoutCollection.layouts.first).frame.width, accuracy: 0.5, "All of it is drawn as selected: \(text)")
        }

        // Dragged from its first letter, at the right, to the left edge.
        let layoutCollection = try layouts(of: ["שלום עולם"])
        let frame = try XCTUnwrap(layoutCollection.layouts.first).frame
        let first = try XCTUnwrap(layoutCollection.closestPosition(to: CGPoint(x: frame.maxX, y: frame.midY)))
        let last = try XCTUnwrap(layoutCollection.closestPosition(to: CGPoint(x: frame.minX, y: frame.midY)))
        XCTAssertEqual(layoutCollection.attributedText(in: TextRange(from: first, to: last)).string, "שלום עולם")
        let word = try XCTUnwrap(layoutCollection.wordRange(for: first))
        XCTAssertEqual(layoutCollection.attributedText(in: word).string, "שלום")
    }

    /// Code with an empty first line could not be selected, and with an empty last line it was copied without the letters before it.
    func testEmptyLinesAtTheEdgesKeepTheTextWhole() throws {
        for text in ["\nlet a = 1", "\n\nlet a = 1", "let a = 1\n", "let a = 1\nlet b = 2\n", "a\n\nb\n\n"] {
            let copied = textOfAll(try layouts(of: [text]))
            XCTAssertEqual(copied.trimmingCharacters(in: .newlines), text.trimmingCharacters(in: .newlines), text.debugDescription)
            XCTAssertEqual(copied.hasPrefix("\n"), text.hasPrefix("\n"), text.debugDescription)
        }
    }

    /// Option-Shift-Left from the start of a paragraph went over the last word of the one before when it was a single letter.
    func testTheWordBeforeAParagraphMayBeOneLetter() throws {
        let layoutCollection = try layouts(of: ["plan b", "next"])
        let start = try XCTUnwrap(layoutCollection.position(at: 1, localCharacterIndex: 0))
        let previousWord = try XCTUnwrap(layoutCollection.previousWord(from: start))
        XCTAssertEqual(layoutCollection.characterIndex(at: previousWord), 5)
    }

    // MARK: What a copy writes

    private func parsed(_ markdown: String) throws -> AttributedString {
        try AttributedStringMarkdownParser(baseURL: nil, syntaxExtensions: [.math]).attributedString(for: markdown)
    }

    /// Each value after an empty cell was copied one column to the left, under another heading.
    func testACopiedTableKeepsItsEmptyCells() throws {
        let table = try parsed("| | Cutoff | Linear |\n|---|:-:|--:|\n| A | 0 | |\n| B | | 3 |")
        let formatter = Formatter(table)
        XCTAssertEqual(formatter.plainText(), ",Cutoff,Linear\nA,0,\nB,,3")
        XCTAssertEqual(HTMLToMarkdown.markdown(from: formatter.html()),
                       "|  | Cutoff | Linear |\n| --- | --- | --- |\n| A | 0 |  |\n| B |  | 3 |")

        // A selection within a row has only what it goes over.
        func copy(from start: String, to end: String) throws -> String {
            let range = try XCTUnwrap(table.range(of: start)).lowerBound..<(try XCTUnwrap(table.range(of: end)).upperBound)
            return Formatter(AttributedString(table[range])).plainText()
        }
        XCTAssertEqual(try copy(from: "Linear", to: "Linear"), "Linear")
        XCTAssertEqual(try copy(from: "B", to: "3"), "B,,3")
        XCTAssertEqual(try copy(from: "Linear", to: "0"), ",,Linear\nA,0,")
    }

    /// A long formula is drawn in pieces, and only the first gave a copy: a selection that began after it left the formula out.
    func testASelectionThatBeginsInsideAFormulaCopiesIt() throws {
        let text = try parsed("Energy $E = mc^2$ is conserved.")
        let pieces = text.runs.filter { run in run.textual.attachment != nil }
        XCTAssertEqual(pieces.count, 2)
        let secondPieceStart = try XCTUnwrap(pieces.last).range.lowerBound
        XCTAssertEqual(Formatter(AttributedString(text[secondPieceStart...])).plainText(), "$E = mc^2$ is conserved.")
        XCTAssertEqual(Formatter(text).plainText(), "Energy $E = mc^2$ is conserved.", "Once when all of it is selected.")
    }

    /// Each part of a link, or of bold text, that holds code, a formula or italics was copied as a link or bold text of its own.
    func testALinkOrBoldTextIsCopiedInOnePiece() throws {
        for markdown in [
            "[a $x$ b](https://example.com)",
            "**bold with `code`, $x^2 + y^2 = z^2$ and *italics* in it** end",
            "*a **b** c* and ~~d `e` f~~",
            "**[a](https://example.com/a) $x$ c** end",
            "[one](https://example.com/a)[two](https://example.com/b) **three** four **five**",
        ] {
            XCTAssertEqual(HTMLToMarkdown.markdown(from: Formatter(try parsed(markdown)).html()), markdown)
        }
        let selection = try parsed("**bold $x$ text**")
        let formulaStart = try XCTUnwrap(selection.runs.first { run in run.textual.attachment != nil }).range.lowerBound
        XCTAssertEqual(Formatter(AttributedString(selection[formulaStart...])).html(), "<p><strong>$x$ text</strong></p>")
    }

    /// Text read aloud has attributes for each word, and code was copied as one piece of code for each.
    func testCodeWithAttributesInItIsCopiedInOnePiece() throws {
        var text = try parsed("**run `make all now`** end")
        let word = try XCTUnwrap(text.range(of: "all"))
        text[word].backgroundColor = .yellow
        XCTAssertEqual(Formatter(text).html(), "<p><strong>run <code>make all now</code></strong> end</p>")
    }

    /// `\ce{H2O}` was copied as the `\mathrm` it is drawn with, and a command of the formula's own as what it stands for.
    func testAFormulaIsCopiedAsItIsWritten() throws {
        let parser = AttributedStringMarkdownParser(baseURL: nil, syntaxExtensions: [.math(drawnAs: ReadingMathPreparation.drawnLatex)])
        for formula in [#"$\ce{2H2 + O2 -> 2H2O}$"#, #"$\newcommand{\R}{\mathbb{R}}\R^n = \R \times \R$"#, #"$$\begin{align} a &= b \tag{2} \\ c &= d \end{align}$$"#,
                        #"$\lvert x \rvert = 1{,}5$"#, "$E = mc^2$"] {
            let prepared = ReadingMathPreparation.inliningEquationNumbers(in: ObsidianInlineMarkup.preparedForReading("So " + formula + " holds.", colorsEnabled: false,
                                                                                                                     paletteHexByName: [:]))
            let text = try parser.attributedString(for: prepared)
            XCTAssertTrue(text.runs.contains { run in run.textual.attachment != nil }, "Drawn: \(formula)")
            XCTAssertEqual(Formatter(text).plainText().replacingOccurrences(of: " ", with: ""), "So\(formula)holds.".replacingOccurrences(of: " ", with: ""))
        }
    }

    /// `$x^2 + 1 = y$` was drawn as "y 1 = x² +" among Arabic or Hebrew words, whose order its pieces took.
    func testAFormulaAmongWordsFromRightToLeftIsDrawnFromLeftToRight() throws {
        let parser = AttributedStringMarkdownParser(baseURL: nil, syntaxExtensions: [.math])
        for (text, width) in [("نص $x^2 + 1 = y$ نص", CGFloat(400)), ("טקסט $x^2 + 1 = y$ ואז $a = b$.", 400), ("see שלום $x^2 + 1 = y$", 400), ("نص قبل المعادلة $x^2 + 1 = y$ نص", 120)] {
            let receiver = LayoutReceiver()
            let fragment = TextFragment(try parser.attributedString(for: text)).overlayTextLayoutCollection { layoutCollection in
                receiver.receive(layoutCollection)
            }
            let hostingView = NSHostingView(rootView: fragment.frame(width: width, alignment: .leading))
            hostingView.frame = CGRect(x: 0, y: 0, width: width, height: 400)
            hostingView.layoutSubtreeIfNeeded()
            let layoutCollection = try XCTUnwrap(receiver.layoutCollection)

            let lines = try XCTUnwrap(layoutCollection.layouts.first as? LiveTextLayout).base
            var pieceIndexesOfLines: [[Int]] = []
            for line in lines {
                let pieces = line.filter { run in run.attachment != nil }.sorted { leftRun, rightRun in leftRun.typographicBounds.rect.minX < rightRun.typographicBounds.rect.minX }
                pieceIndexesOfLines.append(pieces.compactMap { run in (run.attachment?.base as? MathAttachment)?.pieceIndex })
            }
            let formulaInOneLine = pieceIndexesOfLines.first { pieceIndexes in pieceIndexes.count >= 3 }
            if width == 400 {
                XCTAssertTrue(try XCTUnwrap(formulaInOneLine).contains([0, 1, 2]), "\(text): \(pieceIndexesOfLines)")
            } else {
                XCTAssertEqual(pieceIndexesOfLines.flatMap { pieceIndexes in pieceIndexes }, [0, 1, 2], text)
            }
            let range = TextRange(start: layoutCollection.startPosition, end: layoutCollection.endPosition)
            XCTAssertEqual(Formatter(layoutCollection.attributedText(in: range)).plainText(), text, "A copy has no direction marks in it.")
        }
    }
}
#endif
