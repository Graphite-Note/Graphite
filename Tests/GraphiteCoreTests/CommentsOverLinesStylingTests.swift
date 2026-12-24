/**
 * File: CommentsOverLinesStylingTests.swift
 * -----------------------------------------
 * Layer: Tests (Graphite Core)
 * Description: The editor's scanner carries a `%%` comment from line to line, past code and math, and says when an edit
 *              opens or closes one for the lines below.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class CommentsOverLinesStylingTests: XCTestCase {
    /// The parts of `note` the scanner says are in a comment, in order.
    private func comments(in note: String) -> [String] {
        let text = note as NSString
        return MarkdownStyleScanner.spans(in: text, range: NSRange(location: 0, length: text.length))
            .filter { span in span.style == .comment }.map { span in text.substring(with: span.range) }
    }

    func testACommentGoesOnToTheLineThatClosesIt() {
        XCTAssertEqual(comments(in: "above\n%%\nhidden\n\n- item\n> quote\n# Heading\n%% below\nend\n"),
                       ["%%", "hidden", "item", "quote", "Heading", "%%"])
        XCTAssertEqual(comments(in: "a %%b\nc %% d %%e\nf%% g\n"), ["%%b", "c %%", "%%e", "f%%"])
        XCTAssertEqual(comments(in: "one %%a%% two %%b%%\nthree\n"), ["%%a%%", "%%b%%"])
        XCTAssertEqual(comments(in: "no comment, 50% and 20 % off\n"), [])
    }

    func testACommentThatIsNotClosedGoesOnToTheEnd() {
        XCTAssertEqual(comments(in: "a\n%%\nb\nc"), ["%%", "b", "c"])
    }

    func testPercentSignsInCodeAndMathOpenAndCloseNoComment() {
        XCTAssertEqual(comments(in: "`50%%` off\ntext\n"), [])
        XCTAssertEqual(comments(in: "```python\n# %% cell\n```\ntext\n"), [])
        XCTAssertEqual(comments(in: "$$\nx %% a remark\n$$\ntext\n"), [])
        XCTAssertEqual(comments(in: "%%\n```\n%%\n```\nstill\n%%\ntext\n"), ["%%", "still", "%%"])
        XCTAssertEqual(comments(in: "> %%\n> ```\n> code\nleft the quote\n%% text\n"), ["%%", "left the quote", "%%"])
    }

    func testAPropertysPercentSignsOpenNoComment() {
        XCTAssertEqual(comments(in: "---\ndiscount: 50%%\n---\ntext\n"), [])
    }

    /// A line far below its comment's start, asked for alone, as a typed letter asks for it.
    func testALineFarBelowTheStartOfItsCommentIsInIt() {
        let filling = String(repeating: "A line of the comment.\n", count: 900)
        for (start, isComment) in [("%%\n", true), ("%%\n%%\n", false)] {
            let text = "above\n\(start)\(filling)last\n" as NSString
            let spans = MarkdownStyleScanner.spans(in: text, range: text.range(of: "last"))
            XCTAssertEqual(spans.contains { span in span.style == .comment && text.substring(with: span.range) == "last" }, isComment, start)
        }
    }

    // MARK: What an edit changes below its lines

    private func changesCommentBelow(_ before: String, _ after: String, above: String = "above\n") -> Bool {
        let text = "\(above)\(after)\nbelow\n" as NSString
        let editedLines = NSRange(location: (above as NSString).length, length: (after as NSString).length)
        return MarkdownStyleScanner.changesCommentBelow(from: before as NSString, to: after as NSString, editedLines: editedLines, in: text)
    }

    func testOnlyAnEditThatOpensOrClosesACommentChangesTheLinesBelow() {
        XCTAssertTrue(changesCommentBelow("a %", "a %%"), "Opened")
        XCTAssertTrue(changesCommentBelow("a %%b%%", "a %%b%"), "No longer closed")
        XCTAssertTrue(changesCommentBelow("a %%", "a `%%`"), "Made code")
        XCTAssertFalse(changesCommentBelow("plain", "plain text"))
        XCTAssertFalse(changesCommentBelow("a %%b", "a %%bc"), "A letter in a comment")
        XCTAssertFalse(changesCommentBelow("a", "a %%b%%"), "A whole comment")
        XCTAssertFalse(changesCommentBelow("%%\nhidden\n%%", "%%\nhidden more\n%%"))
    }

    func testPercentSignsTypedInCodeChangeNothingBelow() {
        XCTAssertFalse(changesCommentBelow("# %", "# %%", above: "```python\n"))
        XCTAssertFalse(changesCommentBelow("x %", "x %%", above: "$$\n"))
    }

    /// Code in a quote ends with its quote, also when no fence closes it, so the line below the quote may open a comment.
    func testPercentSignsTypedRightBelowAQuoteWithOpenCodeChangeTheLinesBelow() {
        XCTAssertTrue(changesCommentBelow("a %", "a %%", above: "> ```\n> code\n"))
        XCTAssertFalse(changesCommentBelow("> a %", "> a %%", above: "> ```\n> code\n"), "Still in the code")
    }
}
