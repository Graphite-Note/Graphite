import GraphiteTestSupport
import XCTest
@testable import GraphiteCore

final class LinkLocatorTests: XCTestCase {
    func testFindsTheLinkAroundACharacter() throws {
        let line = "See [[Lab notebook#Result|the result]] and [the slides](Slides.pdf#page=3), or ![[Diagram.png]] and [a site](https://example.com)."
        let source = line as NSString
        let wikilinkStart = source.range(of: "[[Lab").location
        XCTAssertEqual(LinkLocator.link(in: line, at: wikilinkStart + 5, includesEnd: false), .note(target: "Lab notebook#Result", isWiki: true),
                       "The alias is not part of the target.")
        let markdownStart = source.range(of: "[the slides]").location
        XCTAssertEqual(LinkLocator.link(in: line, at: markdownStart + 2, includesEnd: false), .note(target: "Slides.pdf#page=3", isWiki: false))
        XCTAssertNil(LinkLocator.link(in: line, at: source.range(of: "Diagram").location, includesEnd: false), "An embed is not a link to follow.")
        XCTAssertEqual(LinkLocator.link(in: line, at: source.range(of: "a site").location, includesEnd: false), .web(try XCTUnwrap(URL(string: "https://example.com"))))
        XCTAssertNil(LinkLocator.link(in: line, at: 1, includesEnd: false))
    }

    func testALocatedLinkGivesTheWholeLinkWrittenInTheLine() throws {
        let line = "See [[Lab notebook#Result|the result]] and [the slides](Slides.pdf#page=3)."
        let source = line as NSString
        let wikilink = try XCTUnwrap(LinkLocator.locatedLink(in: line, at: source.range(of: "result]]").location, includesEnd: false))
        XCTAssertEqual(wikilink.link, .note(target: "Lab notebook#Result", isWiki: true))
        XCTAssertEqual(source.substring(with: wikilink.range), "[[Lab notebook#Result|the result]]", "The alias and the brackets are part of the link.")
        let markdownLink = try XCTUnwrap(LinkLocator.locatedLink(in: line, at: source.range(of: "slides").location, includesEnd: false))
        XCTAssertEqual(source.substring(with: markdownLink.range), "[the slides](Slides.pdf#page=3)")
        XCTAssertEqual(LinkLocator.link(in: line, at: source.range(of: "slides").location, includesEnd: false), markdownLink.link)
    }

    /// Reading `[[` before a very long line used up the pattern's stack, which ends the search: no link further on was found.
    func testALongLineAfterBracketsThatOpenNoLinkHidesNoOther() {
        for opening in ["[[", "![[", "[[a|"] {
            let text = "[[First]] " + opening + String(repeating: "word ", count: 160_000) + "\n[[Second]]"
            XCTAssertEqual(LinkLocator.links(in: text).map(\.link), [.note(target: "First", isWiki: true), .note(target: "Second", isWiki: true)], opening)
        }
    }

    func testTheCursorRightAfterALinkCountsOnlyWhenAsked() {
        let line = "Read [[Zebra note]]"
        let end = (line as NSString).length
        XCTAssertNil(LinkLocator.link(in: line, at: end, includesEnd: false))
        XCTAssertEqual(LinkLocator.link(in: line, at: end, includesEnd: true), .note(target: "Zebra note", isWiki: true))
    }

    /// A property's text lists every link it holds, in order, as the note's text would follow them (asked for
    /// 2026-12-14: links in properties did not open).
    func testListsEveryLinkOfATextInOrderWithoutEmbedsOrAddressesInsideLinks() throws {
        let text = "See [[Welcome|the start]], ![[Diagram.png]], [Apple](https://www.apple.com), [notes](Lab%20notes.md) and https://example.com."
        let source = text as NSString
        let links = LinkLocator.links(in: text)
        XCTAssertEqual(links.map(\.link), [.note(target: "Welcome", isWiki: true), .web(try XCTUnwrap(URL(string: "https://www.apple.com"))),
                                            .note(target: "Lab%20notes.md", isWiki: false), .web(try XCTUnwrap(URL(string: "https://example.com")))])
        XCTAssertEqual(links.map { link in source.substring(with: link.range) },
                       ["[[Welcome|the start]]", "[Apple](https://www.apple.com)", "[notes](Lab%20notes.md)", "https://example.com"],
                       "The address inside the Markdown link is not a second link, and the sentence's full stop is not part of the last.")
        XCTAssertTrue(LinkLocator.links(in: "plain words").isEmpty)
    }

    /// Obsidian writes a heading of a Markdown link percent-encoded (`Note.md#Second%20law`). The heading is found by its own text;
    /// the path stays encoded, so that an encoded “#” of a file's name starts no heading.
    func testTheHeadingOfAMarkdownLinkIsDecodedAndItsPathIsNot() {
        let expected = LinkInText.note(target: "C%23%20notes.md#Second law", isWiki: false)
        XCTAssertEqual(LinkLocator.link(in: "See [law](C%23%20notes.md#Second%20law).", at: 6, includesEnd: false), expected)
        XCTAssertEqual(LinkLocator.links(in: "See [law](C%23%20notes.md#Second%20law).").map(\.link), [expected])
        XCTAssertEqual(LinkLocator.link(in: "[half](Note.md#50% done)", at: 2, includesEnd: false), .note(target: "Note.md#50% done", isWiki: false))
    }
}
