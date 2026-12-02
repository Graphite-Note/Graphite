/**
 * File: LivePreviewHTMLTextSizeTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Live Preview's editor draws `<small>`, `<big>`, `<font size>` and `<span style="font-size">` on a paragraph's
 *              lines in their size with their tags hidden off the cursor, hides a `<div>` wrapper line, keeps source mode
 *              as written, and sizes text once however often it is restyled (HUNT-400).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class LivePreviewHTMLTextSizeTests: XCTestCase {
    private let note = "Normal <small>small</small> and <span style=\"font-size:12px\">twelve</span> and <font size=\"1\" color=\"#ff0000\">tiny</font> end\n"

    private func styled(_ note: String, configuration: EditorConfiguration = EditorConfiguration(mode: .livePreview),
                        revealedSelection: NSRange? = nil) -> NSTextStorage {
        let textStorage = NSTextStorage(string: note)
        let styler = MarkdownTextStyler(configuration: configuration, accentColor: .systemBlue)
        styler.applyStyles(to: textStorage, editedRange: NSRange(location: 0, length: 0), restyleEverything: true,
                            revealedMarkup: revealedSelection.map { selection in RevealedMarkup(selection: selection, in: note as NSString) }, concealedBlocks: [])
        return textStorage
    }

    private func pointSize(of word: String, in note: String, _ textStorage: NSTextStorage) throws -> CGFloat {
        let location = (note as NSString).range(of: word).location
        return try XCTUnwrap(textStorage.attribute(.font, at: location, effectiveRange: nil) as? NSFont).pointSize
    }

    private func isHidden(_ tag: String, in note: String, _ textStorage: NSTextStorage) -> Bool {
        MarkdownTextStyler.touchesConcealedMarkup((note as NSString).range(of: tag), in: textStorage)
    }

    func testSizeTagsOnAParagraphsLineDrawTheirTextInTheirSizeWithTheirTagsHidden() throws {
        let textStorage = styled(note)
        let normal = try pointSize(of: "Normal", in: note, textStorage)
        XCTAssertEqual(try pointSize(of: "small<", in: note, textStorage), normal / 1.2, accuracy: 0.01)
        XCTAssertEqual(try pointSize(of: "twelve", in: note, textStorage), normal * 0.75, accuracy: 0.01)
        XCTAssertEqual(try pointSize(of: "tiny", in: note, textStorage), normal * 10 / 16, accuracy: 0.01)
        XCTAssertEqual(try pointSize(of: " end", in: note, textStorage), normal)
        for tag in ["<small>", "</small>", "<span style=\"font-size:12px\">", "</span>", "<font size=\"1\" color=\"#ff0000\">", "</font>"] {
            XCTAssertTrue(isHidden(tag, in: note, textStorage), tag)
        }
        let tinyColor = textStorage.attribute(.foregroundColor, at: (note as NSString).range(of: "tiny").location, effectiveRange: nil) as? NSColor
        XCTAssertEqual(tinyColor, NSColor.legibleNoteText(hex: "#ff0000"))
    }

    func testTheTagsShowWhileTheCursorIsInTheirTextWhichKeepsItsSize() throws {
        let twelve = (note as NSString).range(of: "twelve")
        let textStorage = styled(note, revealedSelection: NSRange(location: twelve.location + 2, length: 0))
        XCTAssertFalse(isHidden("<span style=\"font-size:12px\">", in: note, textStorage))
        XCTAssertTrue(isHidden("<small>", in: note, textStorage), "Tags away from the cursor stay hidden.")
        XCTAssertEqual(try pointSize(of: "twelve", in: note, textStorage), try pointSize(of: "Normal", in: note, textStorage) * 0.75, accuracy: 0.01)
    }

    /// `<div style="font-size: 80%">` before a blank line wraps the table after it; Obsidian draws it as an empty block.
    func testAWrapperLineIsHiddenOffItsLineAndShownOnIt() {
        let wrapped = "<div style=\"font-size: 80%\">\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\n</div>\n\nAfter\n"
        let source = wrapped as NSString
        let offTheLines = styled(wrapped, revealedSelection: NSRange(location: source.range(of: "After").location, length: 0))
        XCTAssertTrue(isHidden("<div style=\"font-size: 80%\">", in: wrapped, offTheLines))
        XCTAssertTrue(isHidden("</div>", in: wrapped, offTheLines))
        let onTheLine = styled(wrapped, revealedSelection: NSRange(location: 3, length: 0))
        XCTAssertFalse(isHidden("<div style=\"font-size: 80%\">", in: wrapped, onTheLine))
        XCTAssertTrue(isHidden("</div>", in: wrapped, onTheLine))
    }

    /// The cursor leaving a closing wrapper restyles its line alone, whose paragraph holds no opening tag: the tag
    /// stayed shown on the iPad until this test.
    func testAClosingWrapperIsHiddenAgainWhenTheCursorLeavesIt() throws {
        let wrapped = "<div style=\"font-size: 80%\">\n\n| a | b |\n| - | - |\n\n</div>\n\n<table>\n<tr><td>x</td></tr>\n</table>\n"
        let source = wrapped as NSString
        let closing = source.range(of: "</div>")
        let styler = MarkdownTextStyler(configuration: EditorConfiguration(mode: .livePreview), accentColor: .systemBlue)
        let onTheWrapper = RevealedMarkup(selection: NSRange(location: closing.location, length: 0), in: source)
        let textStorage = NSTextStorage(string: wrapped)
        styler.applyStyles(to: textStorage, editedRange: NSRange(location: 0, length: 0), restyleEverything: true, revealedMarkup: onTheWrapper, concealedBlocks: [])
        XCTAssertFalse(isHidden("</div>", in: wrapped, textStorage))
        let belowIt = RevealedMarkup(selection: NSRange(location: NSMaxRange(closing) + 1, length: 0), in: source)
        styler.applyRevealedMarkupChange(to: textStorage, from: onTheWrapper, to: belowIt, concealedBlocks: [])
        XCTAssertTrue(isHidden("</div>", in: wrapped, textStorage))
    }

    func testSourceModeShowsTheHTMLAsWritten() throws {
        let textStorage = styled(note, configuration: EditorConfiguration(mode: .source))
        XCTAssertFalse(isHidden("<small>", in: note, textStorage))
        XCTAssertEqual(try pointSize(of: "small<", in: note, textStorage), try pointSize(of: "Normal", in: note, textStorage))
    }

    /// A section is sized whole, past the lines restyled ("still small too" is not among them); sizing it again must
    /// start from the unscaled font, or each restyle of the first line shrinks the last one again.
    func testRestylingSizesTheTextOnceAndAsTheWholeNoteDoes() throws {
        let multiline = "Intro\n\nFirst <small>small\nstill small\nstill small too</small> after\n\nLast line\n"
        let source = multiline as NSString
        let styler = MarkdownTextStyler(configuration: EditorConfiguration(mode: .livePreview), accentColor: .systemBlue)
        let whole = NSTextStorage(string: multiline)
        styler.applyStyles(to: whole, editedRange: NSRange(location: 0, length: 0), restyleEverything: true, revealedMarkup: nil, concealedBlocks: [])
        let restyled = NSTextStorage(string: multiline)
        styler.applyStyles(to: restyled, editedRange: NSRange(location: 0, length: 0), restyleEverything: true, revealedMarkup: nil, concealedBlocks: [])
        for _ in 0..<3 {
            styler.applyStyles(to: restyled, editedRange: source.lineRange(for: NSRange(location: source.range(of: "First").location, length: 0)),
                               restyleEverything: false, revealedMarkup: nil, concealedBlocks: [])
        }
        let normal = try pointSize(of: "Intro", in: multiline, whole)
        for word in ["small\n", "still small\n", "still small too"] {
            XCTAssertEqual(try pointSize(of: word, in: multiline, whole), normal / 1.2, accuracy: 0.01, word)
            XCTAssertEqual(try pointSize(of: word, in: multiline, restyled), normal / 1.2, accuracy: 0.01, word)
        }
    }

    func testNestedSizesMultiplyAndAColourSpanKeepsItsSize() throws {
        let nested = "Normal <small>outer <small>inner</small></small> <span style=\"color:#e03e3e; font-size: 0.5em\">red</span>\n"
        let textStorage = styled(nested)
        let normal = try pointSize(of: "Normal", in: nested, textStorage)
        XCTAssertEqual(try pointSize(of: "outer", in: nested, textStorage), normal / 1.2, accuracy: 0.01)
        XCTAssertEqual(try pointSize(of: "inner", in: nested, textStorage), normal / 1.44, accuracy: 0.01)
        XCTAssertEqual(try pointSize(of: "red", in: nested, textStorage), normal * 0.5, accuracy: 0.01)
        XCTAssertNotEqual(textStorage.attribute(.foregroundColor, at: (nested as NSString).range(of: "red").location, effectiveRange: nil) as? NSColor,
                          MarkdownTextStyler.primaryTextColor)
    }

    /// A bold word in small text is bold and small: the size applies to the font each run has.
    func testSmallBoldTextKeepsItsWeight() throws {
        let bold = "Normal <small>**heavy**</small>\n"
        let textStorage = styled(bold)
        let font = try XCTUnwrap(textStorage.attribute(.font, at: (bold as NSString).range(of: "heavy").location, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))
        XCTAssertEqual(font.pointSize, try pointSize(of: "Normal", in: bold, textStorage) / 1.2, accuracy: 0.01)
    }
}
#endif
