/**
 * File: TypedTextStylingMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: After keys, selections and Undo, the Mac editor's text looks as it does in a note opened with that text.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class TypedTextStylingMacTests: XCTestCase {
    private func type(_ text: String, in fixture: MacMarkdownEditorFixture) {
        fixture.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func fontSize(at location: Int, in fixture: MacMarkdownEditorFixture) -> CGFloat? {
        (fixture.textView.textStorage?.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.pointSize
    }

    /// The empty last line was cut to the note's start, which was styled again instead of the note's end.
    func testDeletingTheUnderlineOnTheLastLineTakesTheHeadingsLookFromTheLineAbove() async throws {
        let text = "First\n\nLast\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        let lastLine = (text as NSString).range(of: "Last").location
        let plainSize = try XCTUnwrap(fontSize(at: lastLine, in: fixture))
        fixture.textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        type("=", in: fixture)
        XCTAssertGreaterThan(try XCTUnwrap(fontSize(at: lastLine, in: fixture)), plainSize, "An underlined line is a heading.")
        fixture.textView.deleteBackward(nil)
        XCTAssertEqual(fixture.textView.string, text)
        XCTAssertEqual(fontSize(at: lastLine, in: fixture), plainSize)
    }

    /// Only one block's fences showed, a different one from start to start of the app.
    func testASelectionFromOneCodeBlockIntoAnotherShowsTheFencesOfBoth() async throws {
        let text = "a\n```\none\n```\n\n```js\ntwo\n```\ntext\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        let source = text as NSString
        var fences: [Int] = []
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: .byLines) { line, range, _, _ in
            if line?.hasPrefix("```") == true { fences.append(range.location) }
        }
        XCTAssertEqual(fences.count, 4)
        func shownFences() -> [Int] {
            fences.filter { fence in fixture.textView.textStorage?.attribute(.foregroundColor, at: fence, effectiveRange: nil) as? NSColor != .clear }
        }
        XCTAssertEqual(shownFences(), [])
        let start = source.range(of: "one").location, end = NSMaxRange(source.range(of: "two"))
        fixture.textView.setSelectedRange(NSRange(location: start, length: end - start))
        XCTAssertEqual(shownFences(), fences)
        fixture.textView.setSelectedRange(NSRange(location: source.length, length: 0))
        XCTAssertEqual(shownFences(), [], "Left, both blocks hide them again.")
    }

    /// The line was drawn as a formula made of what lay between its first and its last character.
    func testALineOfAnOpenMathBlockThatBeginsWithADollarSignIsNotDrawnAsAFormula() async throws {
        let text = "$$\nx\n$1.\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        let line = (text as NSString).range(of: "$1.")
        for cursor in [0, line.location + 1, (text as NSString).length] {
            fixture.textView.setSelectedRange(NSRange(location: cursor, length: 0))
            for location in line.location..<NSMaxRange(line) {
                XCTAssertNil(fixture.textView.textStorage?.attribute(ConcealedReplacement.attributeKey, at: location, effectiveRange: nil), "\(location), cursor at \(cursor)")
            }
        }
    }

    /// Only the lines beside the key were styled again: the words below stayed red and the tag at their end out of sight.
    func testBreakingATagTakesItsColorFromAllTheLinesItWentOver() async throws {
        let text = "one <span style=\"color:red\">two\nthree\nfour\nfive\nsix</span> seven\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        func color(of word: String) -> NSColor? {
            let location = (fixture.textView.string as NSString).range(of: word).location
            return fixture.textView.textStorage?.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
        }
        let red = try XCTUnwrap(color(of: "five"))
        XCTAssertNotEqual(red, color(of: "seven"))
        fixture.textView.setSelectedRange(NSRange(location: (text as NSString).range(of: "span").location, length: 0))
        type("x", in: fixture)
        for word in ["two", "three", "four", "five", "six"] { XCTAssertEqual(color(of: word), color(of: "seven"), word) }
        XCTAssertNotEqual(color(of: "</span>"), .clear, "A tag that closes nothing is text.")
        fixture.textView.deleteBackward(nil)
        for word in ["two", "three", "four", "five", "six"] { XCTAssertEqual(color(of: word), red, word) }
    }

    /// No line beside the key changes: the words two lines down stayed red, in a comment.
    func testACommentOpenedAboveATagTakesItsColor() async throws {
        let text = "one\ntwo\n<font color=\"red\">three</font> --> four\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        func color(of word: String) -> NSColor? {
            let location = (fixture.textView.string as NSString).range(of: word).location
            return fixture.textView.textStorage?.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
        }
        let red = try XCTUnwrap(color(of: "three")), plain = try XCTUnwrap(color(of: "two"))
        XCTAssertNotEqual(red, plain)
        fixture.textView.setSelectedRange(NSRange(location: 3, length: 0))
        type("<!--", in: fixture)
        XCTAssertNotEqual(color(of: "three"), red)
        fixture.textView.deleteBackward(nil)
        XCTAssertEqual(color(of: "three"), red)
    }

    /// Folding the item takes the diagram away, and the lines it hid below the item stayed out of sight.
    func testFoldingAnItemWithADiagramThatGoesOnBelowItShowsTheLinesBelow() async throws {
        let text = "one\n\n2) two\n    ```mermaid\n\n- three\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        fixture.coordinator.environment = LivePreviewEnvironment(
            root: fixture.session.vaultRoot, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
            resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: { _ in }
        )
        fixture.coordinator.restyleEverything(in: fixture.textView, forcesBlockScan: true)
        let line = (text as NSString).range(of: "- three").location
        XCTAssertEqual(fontSize(at: line, in: fixture), 0.01, "In the diagram.")
        let tracking = fixture.coordinator.foldTracking
        tracking.scanIfWaiting()
        fixture.session.foldedKeys = [try XCTUnwrap(tracking.regions.first?.key)]
        fixture.coordinator.applyFolds(in: fixture.textView)
        XCTAssertGreaterThan(try XCTUnwrap(fontSize(at: line, in: fixture)), 5)
        XCTAssertNotNil(fixture.textView.textStorage?.attribute(ConcealedReplacement.codeBlockKey, at: line, effectiveRange: nil))
    }

    /// Read without its list item, a fence indented for the item is text: a key in the code hid the tags in it.
    func testTypingInTheCodeOfANestedListItemLeavesItsTagsInSight() async throws {
        let text = "- one\n    - two\n\n        ```html\n        <span style=\"color:red\">three</span>\n\n        <span style=\"color:red\">four</span>\n        ```\n"
        let fixture = try await MacMarkdownEditorFixture(text: text)
        defer { fixture.tearDown() }
        fixture.window.makeFirstResponder(fixture.textView)
        func fontSizes() -> Set<CGFloat> {
            let source = fixture.textView.string as NSString
            var sizes: Set<CGFloat> = []
            fixture.textView.textStorage?.enumerateAttribute(.font, in: NSRange(location: source.range(of: "<span").location, length: 60)) { font, _, _ in
                if let font = font as? NSFont { sizes.insert(font.pointSize) }
            }
            return sizes
        }
        let sizesInOpenedNote = fontSizes()
        for word in ["three", "four", "one"] {
            fixture.textView.setSelectedRange(NSRange(location: NSMaxRange((fixture.textView.string as NSString).range(of: word)), length: 0))
            type("x", in: fixture)
            XCTAssertEqual(fontSizes(), sizesInOpenedNote, word)
        }
    }
}
#endif
