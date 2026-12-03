/**
 * File: NestedMarkersAndQuoteTextTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Live Preview draws `- - x` as the nested item CommonMark and Reading view make of it, and quotes in the text's own color.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NestedMarkersAndQuoteTextTests: XCTestCase {
    private func styled(_ text: String, configuration: EditorConfiguration = EditorConfiguration(mode: .livePreview)) -> NSTextStorage {
        let textStorage = NSTextStorage(string: text)
        let styler = MarkdownTextStyler(configuration: configuration, accentColor: .systemBlue, drawsConcealedReplacements: true)
        styler.applyStyles(to: textStorage, editedRange: NSRange(location: 0, length: 0), restyleEverything: true, revealedMarkup: nil, concealedBlocks: [])
        return textStorage
    }

    private func replacement(at location: Int, in textStorage: NSTextStorage) -> String? {
        textStorage.attribute(ConcealedReplacement.attributeKey, at: location, effectiveRange: nil) as? String
    }

    private func markers(in line: String) -> [String] {
        let source = line as NSString
        return MarkdownStyleScanner.spans(in: source, range: NSRange(location: 0, length: source.length)).filter { span in span.style == .listMarker }.map { span in source.substring(with: span.range) }
    }

    // MARK: A marker after a marker

    /// `- - x` is an item nested in an empty one, as CommonMark reads it: both markers are list
    /// markers, as both are bullets in Reading view.
    func testAMarkerRightAfterAMarkerIsANestedItemsMarker() {
        XCTAssertEqual(markers(in: "- - 200 g flour"), ["-", "-"])
        XCTAssertEqual(markers(in: "- 1. step"), ["-", "1."])
        XCTAssertEqual(markers(in: "1. * a"), ["1.", "*"])
        XCTAssertEqual(markers(in: "- 6 apples"), ["-"])
        XCTAssertEqual(markers(in: "- -"), ["-"], "A marker with nothing after it is text, as a typed `-` alone is.")
        XCTAssertEqual(markers(in: "- -x"), ["-"])
        XCTAssertEqual(markers(in: "- [ ] - x"), ["-"], "A task's text is text.")
        XCTAssertTrue(MarkdownStyleScanner.spans(in: "- - -", range: NSRange(location: 0, length: 5)).allSatisfy { span in span.style != .listMarker }, "Three dashes are a rule.")
    }

    func testLivePreviewDrawsBothBulletsAndTheNestedTasksCheckbox() {
        let doubled = styled("- - 200 g flour\n")
        XCTAssertEqual(replacement(at: 0, in: doubled), ConcealedReplacement.bullet.rawValue)
        XCTAssertEqual(replacement(at: 2, in: doubled), ConcealedReplacement.bullet.rawValue, "The second dash is a bullet, not text.")
        let nestedTask = styled("- - [ ] buy flour\n")
        XCTAssertEqual(replacement(at: 0, in: nestedTask), ConcealedReplacement.bullet.rawValue, "The outer item keeps its bullet.")
        XCTAssertNotEqual(replacement(at: 2, in: nestedTask), ConcealedReplacement.bullet.rawValue, "The task's checkbox replaces its own bullet.")
        XCTAssertEqual(replacement(at: 4, in: nestedTask), ConcealedReplacement.uncheckedTask.rawValue)
        let task = styled("- [ ] buy flour\n")
        XCTAssertNil(replacement(at: 0, in: task), "A task's bullet is hidden behind its checkbox.")
        XCTAssertEqual(replacement(at: 2, in: task), ConcealedReplacement.uncheckedTask.rawValue)
    }

    // MARK: Quote text

    /// A quote's text is drawn in the text's color, not the muted grey (about 3.4:1 on white);
    /// the bar beside it marks it.
    func testQuoteTextIsDrawnInTheTextsColor() throws {
        let text = "> A quoted line\n"
        let textStorage = styled(text)
        let location = (text as NSString).range(of: "quoted").location
        let color = try XCTUnwrap(textStorage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor)
        XCTAssertEqual(color, MarkdownTextStyler.primaryTextColor)
        XCTAssertEqual(replacement(at: 0, in: textStorage), ConcealedReplacement.quoteBar.rawValue, "The bar still marks the quote.")
    }

    /// A theme that sets `--blockquote-color` keeps its quote color; one that sets only its text
    /// color has its quotes in that color, as Obsidian's quotes inherit it.
    func testAThemesQuoteColorIsKept() throws {
        let defaults: ThemeProbeReading.Values = ["body.fontSize": "16px", "body.color": "rgb(34, 34, 34)", "blockquote.color": "rgb(34, 34, 34)"]
        var themed = defaults
        themed["blockquote.color"] = "rgb(120, 40, 160)"
        XCTAssertEqual(ThemeProbeReading.tokens(themed: themed, defaults: defaults).blockquoteColor?.hex, "#7828a0")
        XCTAssertNil(ThemeProbeReading.tokens(themed: defaults, defaults: defaults).blockquoteColor, "Unchanged, Graphite draws it.")

        var light = ThemeModeTokens()
        light.blockquoteColor = ThemeColor(computedCSS: "rgb(120, 40, 160)")
        var configuration = EditorConfiguration(mode: .livePreview)
        configuration.theme = NoteThemeStyle(tokens: VaultThemeTokens(fingerprint: "quote-test", themeName: "Quote", light: light, dark: light))
        let text = "> A quoted line\n"
        let textStorage = styled(text, configuration: configuration)
        let location = (text as NSString).range(of: "quoted").location
        let color = try XCTUnwrap(textStorage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor)
        XCTAssertEqual(color, configuration.theme?.blockquoteColor)
    }
}
#endif
