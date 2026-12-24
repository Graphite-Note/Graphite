/**
 * File: CommentsOverLinesMacTests.swift
 * -------------------------------------
 * Layer: Tests (Graphite UI)
 * Description: A `%%` comment over several lines is in the comments' quiet color in the Mac editor, also right after an edit
 *              opens it, writes in it or closes it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class CommentsOverLinesMacTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    private func makeEditor(showing note: String) async throws -> MarkdownMacTextView {
        let fixture = try await MacMarkdownEditorFixture(text: note)
        self.fixture = fixture
        return fixture.textView
    }

    private func color(of word: String, in textView: MarkdownMacTextView) throws -> NSColor {
        let found = (textView.string as NSString).range(of: word)
        XCTAssertNotEqual(found.location, NSNotFound, word)
        return try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: found.location, effectiveRange: nil) as? NSColor)
    }

    /// Asserts that the words in the comment are fainter than `plainWords`.
    private func assertComment(_ words: [String], plain plainWords: [String], in textView: MarkdownMacTextView, _ situation: String) throws {
        let textColor = try color(of: "Above", in: textView)
        for word in plainWords { XCTAssertEqual(try color(of: word, in: textView), textColor, "\(word), \(situation)") }
        for word in words { XCTAssertNotEqual(try color(of: word, in: textView), textColor, "\(word), \(situation)") }
        XCTAssertEqual(Set(try words.map { word in try color(of: word, in: textView) }).count, words.isEmpty ? 0 : 1, situation)
    }

    private func type(_ text: String, before word: String, in textView: MarkdownMacTextView) {
        textView.insertText(text, replacementRange: NSRange(location: (textView.string as NSString).range(of: word).location, length: 0))
    }

    func testEachLineOfACommentIsFainterThanTheText() async throws {
        let textView = try await makeEditor(showing: "Above\n\n%%\nhidden\n\n- item\n> quoted\n%%\n\nBelow\n")
        try assertComment(["hidden", "item", "quoted"], plain: ["Below"], in: textView, "as opened")
    }

    /// The editor restyles the lines an edit touches: the lines below followed only when it opened or closed code.
    func testTheLinesBelowFollowACommentAsItIsOpenedWrittenInAndClosed() async throws {
        let textView = try await makeEditor(showing: "Above\n\nfirst\n\nsecond\n\nthird\n")
        type("%", before: "first", in: textView)
        try assertComment([], plain: ["first", "second", "third"], in: textView, "after one sign")
        type("%", before: "first", in: textView)
        try assertComment(["first", "second", "third"], plain: [], in: textView, "after opening it")
        type("new ", before: "second", in: textView)
        try assertComment(["first", "new", "second", "third"], plain: [], in: textView, "after writing in it")
        type("%% ", before: "third", in: textView)
        try assertComment(["first", "second"], plain: ["third"], in: textView, "after closing it")
        type("word ", before: "third", in: textView)
        try assertComment(["first", "second"], plain: ["word", "third"], in: textView, "after writing below it")
        textView.insertText("", replacementRange: (textView.string as NSString).range(of: "%%"))
        try assertComment(["third"], plain: ["first", "second"], in: textView, "after taking its start out")
    }
}
#endif
