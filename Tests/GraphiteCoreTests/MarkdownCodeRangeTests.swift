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

    /// Obsidian reads a line from its start: what opens first, a link or code, holds the other.
    func testBackticksInANotesNameAreNoCode() throws {
        func links(_ text: String) throws -> [String] {
            let links = try MarkdownSemantics.parse(text).links
            XCTAssertEqual(try NoteLinkScanner.links(in: text), links, "A rename finds the same links: \(text)")
            return links.map(\.target)
        }
        func code(_ text: String) -> [String] { MarkdownCodeRanges.ranges(in: text as NSString).map((text as NSString).substring) }
        for (text, targets, spans) in [("[[a `b` c]], ![[the `x`.png]] and `code`", ["a `b` c", "the `x`.png"], ["`code`"]),
                                       ("[[it`s]] and [[it`s]], `code` [[كتاب 🙂]]", ["it`s", "it`s", "كتاب 🙂"], ["`code`"]),
                                       ("| [[a `b` c\\|d]] | `x` |\n| - | - |", ["a `b` c"], ["`x`"]),
                                       ("Type `[[`, then a `name`, then `]]`.", [], ["`[[`", "`name`", "`]]`"]),
                                       ("`x [[a` b]] ``[[a `b` c]]`` it`s [[a `b` c]]", [], ["`x [[a`", "``[[a `b` c]]``", "`s [[a `"]),
                                       ("\\[[a `b` c]] \\\\[[a `b` c]]", ["a `b` c"], ["`b`"])] {
            XCTAssertEqual(try links(text), targets, text)
            XCTAssertEqual(code(text), spans, text)
        }
        XCTAssertEqual(try links("[[List<b>s</b>]]"), ["List<b>s</b>"])
    }

    /// Of two `[[` before one `]]` the first one took the link with it into the code it stands in.
    func testALinkBelowBracketsInCodeIsFound() throws {
        let text = "Type `[[` for a link, as in [[Plan]], and `![[` for ![[a.png]]"
        XCTAssertEqual(try MarkdownSemantics.parse(text).links.map(\.target), ["Plan", "a.png"])
        let line = text as NSString
        XCTAssertEqual(MarkdownStyleScanner.spans(in: line, range: NSRange(location: 0, length: line.length))
            .filter { span in span.style == .link || span.style == .embed }.map { span in line.substring(with: span.range) }, ["Plan", "a.png"])
        XCTAssertEqual(LinkLocator.link(in: text, at: line.range(of: "Plan").location, includesEnd: true), .note(target: "Plan", isWiki: true))
        XCTAssertNil(LinkLocator.link(in: text, at: line.range(of: "[[").location, includesEnd: true))
        XCTAssertEqual(EmbedLocator.embed(at: line.range(of: "a.png").location, in: line)?.target, "a.png")
    }

    /// "%%```", by hand or from the Comment command before, opened code that took the links and tags below the comment from the
    /// backlinks and the search.
    func testAFenceThatACommentLeavesOpenMakesNoCodeOfTheTextBelowIt() throws {
        for comment in ["%%```\ncode\n```%%", "%%```\ncode\n%%", "text %%\n~~~\n%%", "> %%```\n> code\n> ```%%"] {
            let note = comment + "\n\n# Head\n\n[[Link]] #tag\n- [ ] task"
            let source = note as NSString
            XCTAssertFalse(MarkdownCodeRanges.rangeSet(in: source).intersects(source.range(of: "[[Link]]")), comment)
            let semantics = try MarkdownSemantics.parse(note)
            XCTAssertEqual(semantics.links.map(\.target), ["Link"], comment)
            XCTAssertEqual(semantics.tags, ["tag"], comment)
            XCTAssertTrue(SearchContentParts.parts(of: note, scope: .section).contains { part in part.hasPrefix("# Head") }, comment)
            XCTAssertFalse(SearchContentParts.parts(of: note, scope: .task).isEmpty, comment)
        }
        // "5%%" and the first cell marker of the code block below are no comment around the block's fence.
        for block in ["```matlab\n%% Section one\nx = 1;\n```", "~~~\n%% Section one\n~~~", "> ```matlab\n> %% Section one\n> ```"] {
            let note = "Growth was 5%% last year.\n\n\(block)\n\n# Head\n\n[[Link]] #tag\n- [ ] task"
            let semantics = try MarkdownSemantics.parse(note)
            XCTAssertEqual(semantics.links.map(\.target), ["Link"], block)
            XCTAssertEqual(semantics.tags, ["tag"], block)
            XCTAssertFalse(SearchContentParts.parts(of: note, scope: .task).isEmpty, block)
            let source = note as NSString, codeRanges = MarkdownCodeRanges.rangeSet(in: source)
            XCTAssertFalse(codeRanges.intersects(source.range(of: "[[Link]]")), block)
            XCTAssertTrue(codeRanges.intersects(source.range(of: "Section one")), block)
        }
        let commentWithCode = "%%\n```\n[[a]]\n```\n%%\n[[b]]" as NSString
        let codeRanges = MarkdownCodeRanges.rangeSet(in: commentWithCode)
        XCTAssertTrue(codeRanges.intersects(commentWithCode.range(of: "[[a]]")), "Code blocks in a comment stay code.")
        XCTAssertFalse(codeRanges.intersects(commentWithCode.range(of: "[[b]]")))
    }
}
