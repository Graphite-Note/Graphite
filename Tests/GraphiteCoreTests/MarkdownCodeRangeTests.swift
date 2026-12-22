import XCTest
@testable import GraphiteCore

final class MarkdownCodeRangeTests: XCTestCase {
    func testCodeSpansAndFencesAreFound() {
        let text = "Use `![[a.png]]` here\n```\n[[b]]\n```\n[[c]] ``x ` y``" as NSString
        let codeRanges = MarkdownCodeRanges.rangeSet(in: text)
        XCTAssertTrue(codeRanges.intersects(text.range(of: "![[a.png]]")))
        XCTAssertTrue(codeRanges.intersects(text.range(of: "[[b]]")))
        XCTAssertFalse(codeRanges.intersects(text.range(of: "[[c]]")))
        XCTAssertTrue(codeRanges.intersects(text.range(of: "x ` y")))
    }

    /// `[[Plan|`x`]]` and `[[Plan|<i>x</i>]]` were no links in Reading, in the index or in a rename.
    func testCodeAndHTMLInAWikilinksAliasLeaveItALink() throws {
        let text = "# Notes\n[[Plan|the `plan`]], [[Plan|<i>x</i>]] and `[[Code|x]]`, `a [[Cut|b` c]] <b title=\"[[Tag|y]]\">d</b> #todo\n"
        let source = text as NSString

        let semantics = try MarkdownSemantics.parse(text)
        XCTAssertEqual(semantics.links.map(\.target), ["Plan", "Plan"], "A link inside code or a tag stays text.")
        XCTAssertEqual(semantics.links.map(\.label), ["the `plan`", "<i>x</i>"])
        XCTAssertEqual(semantics.links.map { link in source.substring(with: link.range) }, ["[[Plan|the `plan`]]", "[[Plan|<i>x</i>]]"])
        XCTAssertEqual(semantics.tags, ["todo"])
        XCTAssertEqual(try NoteLinkScanner.links(in: text).map(\.range), semantics.links.map(\.range), "A rename finds the same links.")

        let codeRanges = MarkdownCodeRanges.rangeSet(in: source)
        XCTAssertFalse(codeRanges.intersects(source.range(of: "[[Plan|the `plan`]]")), "Live Preview and embeds ask this.")
        XCTAssertTrue(codeRanges.intersects(source.range(of: "[[Code|x]]")))
    }
}
