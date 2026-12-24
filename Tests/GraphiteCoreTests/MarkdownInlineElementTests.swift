import XCTest
@testable import GraphiteCore

/// The inline elements the style scanner reports: which markup belongs to which element,
/// and emphasis around other elements. Live Preview shows an element's markup as a unit.
final class MarkdownInlineElementTests: XCTestCase {
    private func spans(of text: String) -> [MarkdownStyleSpan] {
        let source = text as NSString
        return MarkdownStyleScanner.spans(in: source, range: NSRange(location: 0, length: source.length))
    }

    /// The text of the element each span of `style` belongs to, or nil for a line's own span.
    private func elements(of style: MarkdownStyle, in text: String) -> [String?] {
        spans(of: text).filter { span in span.style == style }.map { span in
            span.inlineElementRange.map { elementRange in (text as NSString).substring(with: elementRange) }
        }
    }

    private func styledText(_ style: MarkdownStyle, in text: String) -> [String] {
        spans(of: text).filter { span in span.style == style }.map { span in (text as NSString).substring(with: span.range) }
    }

    func testEverySpanOfAnElementCarriesTheWholeElement() throws {
        let line = "Use **bold**, *italic*, `code`, $x^2$, [[Note|alias]], ![[Figure.png]], [site](https://a.b), ==mark==, ~~old~~, [^1], ^[aside] and #tag"
        XCTAssertEqual(elements(of: .strong, in: line), ["**bold**"])
        XCTAssertEqual(elements(of: .emphasis, in: line), ["*italic*"])
        XCTAssertEqual(elements(of: .inlineCode, in: line), ["`code`"])
        XCTAssertEqual(elements(of: .math, in: line), ["$x^2$"])
        XCTAssertEqual(elements(of: .link, in: line), ["[[Note|alias]]", "[site](https://a.b)"])
        XCTAssertEqual(elements(of: .embed, in: line), ["![[Figure.png]]"])
        XCTAssertEqual(elements(of: .highlight, in: line), ["==mark=="])
        XCTAssertEqual(elements(of: .strikethrough, in: line), ["~~old~~"])
        XCTAssertEqual(elements(of: .footnote, in: line), ["[^1]", "^[aside]"])
        XCTAssertEqual(elements(of: .tag, in: line), ["#tag"])
        // Every marker is inside the element it opens or closes.
        let source = line as NSString
        for span in spans(of: line) where span.style == .concealableMarker {
            let elementRange = try XCTUnwrap(span.inlineElementRange, source.substring(with: span.range))
            XCTAssertEqual(NSIntersectionRange(elementRange, span.range), span.range)
        }
    }

    /// HUNT-716: the words of code, formulas, tags, addresses and link targets are not checked.
    func testTheSpellingCheckerSkipsWhatIsNoProse() {
        let text = "Prose `code` $x$ #tag https://example.com/a [label](https://b.com) [[Target|alias]] ^id\n```\nlet\n```\nEnd" as NSString
        let skippedRanges = MarkdownStyleScanner.spans(in: text, range: NSRange(location: 0, length: text.length))
            .filter(\.isSkippedBySpellingChecker).map(\.range)
        func isSkipped(_ word: String) -> Bool {
            let wordRange = text.range(of: word)
            return skippedRanges.contains { range in NSIntersectionRange(range, wordRange) == wordRange }
        }
        for word in ["code", "x", "tag", "example", "b.com", "Target", "id", "let"] { XCTAssertTrue(isSkipped(word), word) }
        for word in ["Prose", "label", "alias", "End"] { XCTAssertFalse(isSkipped(word), word) }
    }

    /// A link whose text holds code or a formula was not drawn as a link, and bold in one showed its stars.
    func testALinksTextHoldsCodeFormulasAndEmphasis() {
        let link = "[the `sort()` call of $x$, **bold** and ==marked==](https://example.com)"
        let line = "See " + link + " and **[all](Plan.md)**"
        XCTAssertEqual(elements(of: .link, in: line), [link, "[all](Plan.md)"])
        XCTAssertEqual(styledText(.link, in: line).first, "the `sort()` call of $x$, **bold** and ==marked==")
        XCTAssertEqual(styledText(.inlineCode, in: line), ["sort()"])
        XCTAssertEqual(styledText(.math, in: line), ["$x$"])
        XCTAssertEqual(styledText(.strong, in: line), ["[all](Plan.md)", "bold"])
        XCTAssertEqual(styledText(.highlight, in: line), ["marked"])
        XCTAssertEqual(styledText(.concealableMarker, in: line).filter { marker in marker.hasPrefix("](") }, ["](https://example.com)", "](Plan.md)"])
        XCTAssertEqual(styledText(.link, in: "[text [inner] more](Plan.md) and [a [b](c)"), ["text [inner] more", "b"], "A link's brackets pair up.")
        XCTAssertEqual(styledText(.link, in: "`[a](b` c) and [a `](b)` c"), [], "A bracket or an address in code makes no link.")
        XCTAssertEqual(styledText(.strong, in: "**a [b** c](d)"), [], "Emphasis does not cross a link's edge.")
    }

    /// A table of contents showed the source of its headings' formulas. Drawn in the link, they show their source with it.
    func testAFormulaInTheHeadingALinkNamesIsStyledInTheLink() {
        let link = #"[[#0.2 Nombres ($\mathbb{N}$, $\mathbb{Z}$)]]"#
        XCTAssertEqual(styledText(.math, in: "- " + link), [#"$\mathbb{N}$"#, #"$\mathbb{Z}$"#])
        XCTAssertEqual(elements(of: .math, in: "- " + link), [link, link], "They belong to the whole link.")
        XCTAssertEqual(styledText(.link, in: "- " + link), [#"0.2 Nombres ($\mathbb{N}$, $\mathbb{Z}$)"#])
        XCTAssertEqual(styledText(.math, in: "[[Sets#The $x$ law#Of $y$]]"), ["$x$", "$y$"])
        for line in ["[[Cost $x$]]", "[[Plan#The $x$ law|costs $5$ now]]", "[[US$#A]] and [[A$#B]]", "[[#From $5 to $6]]", "![[Sets#The $x$ law]]"] {
            XCTAssertEqual(styledText(.math, in: line), [], line)
        }
    }

    func testSubpathSeparatorBelongsToItsLink() {
        XCTAssertEqual(elements(of: .subpathSeparator, in: "See [[Logic design#Saturation]] here"), ["[[Logic design#Saturation]]"])
        XCTAssertEqual(elements(of: .link, in: "See [[#Heading]]"), ["[[#Heading]]"])
    }

    func testMarkersOfALineBelongToTheLine() {
        let note = "## Heading\n- item\n- [ ] task\n> quote\nA block ^block-id\n[^1]: definition\n"
        for span in spans(of: note) where [.concealableMarker, .listMarker, .taskMarker, .syntaxMarker, .heading(level: 2), .quote].contains(span.style) {
            XCTAssertNil(span.inlineElementRange, (note as NSString).substring(with: span.range))
        }
        XCTAssertEqual(styledText(.concealableMarker, in: note), ["## ", "^block-id"])
    }

    func testEmphasisHoldsOtherElementsWhole() {
        let line = "**bold with _italic_ and [[link]]**"
        XCTAssertEqual(styledText(.strong, in: line), ["bold with _italic_ and [[link]]"])
        XCTAssertEqual(elements(of: .strong, in: line), [line])
        XCTAssertEqual(styledText(.emphasis, in: line), ["italic"])
        XCTAssertEqual(elements(of: .emphasis, in: line), ["_italic_"])
        XCTAssertEqual(styledText(.link, in: line), ["link"])
        XCTAssertEqual(elements(of: .link, in: line), ["[[link]]"])

        XCTAssertEqual(styledText(.emphasis, in: "*see `code` and $x$*"), ["see `code` and $x$"])
        XCTAssertEqual(styledText(.highlight, in: "==a [site](https://a.b) b=="), ["a [site](https://a.b) b"])
        XCTAssertEqual(styledText(.strikethrough, in: "~~old [[Note]]~~"), ["old [[Note]]"])
        XCTAssertEqual(styledText(.strong, in: "**[[Note]]**"), ["[[Note]]"])
    }

    /// A delimiter inside code, a formula or a link is that element's text.
    func testDelimitersInsideOtherElementsAreNotEmphasis() {
        XCTAssertEqual(styledText(.strong, in: "**a `x**y` b**"), ["a `x**y` b"])
        XCTAssertEqual(styledText(.emphasis, in: "[[my_note_name]] and _real_"), ["real"])
        XCTAssertEqual(styledText(.emphasis, in: "$a_1 + b_2$ plain"), [])
        XCTAssertEqual(styledText(.highlight, in: "==a $x==y$ b=="), ["a $x==y$ b"])
        XCTAssertEqual(styledText(.strong, in: "`**not bold**` text"), [])
        XCTAssertEqual(styledText(.emphasis, in: "*open `code*` text"), [])
    }

    /// Live Preview showed the inner stars of `***both***`, and all of them where an italic held a `_` or bold text.
    func testBoldAndItalicTogetherOrInsideEachOtherArePairedAsInReading() {
        for (line, bold, italic) in [
            ("***both***", ["both"], ["**both**"]),
            ("***both* bold**", ["*both* bold"], ["both"]),
            ("**bold *both***", ["bold *both*"], ["both"]),
            ("*italic **both** italic*", ["both"], ["italic **both** italic"]),
            ("_see file_name here_", [], ["see file_name here"]),
            ("*un*believable and 这是*重点*内容", [], ["un", "重点"]),
            ("**Note:**text and **(a)**b", ["Note:", "(a)"], []),
            ("**a** b **c** *d*", ["a", "c"], ["d"]),
            ("my__name__here and a_b_c", [], []),
            ("5 * 3 * 2, 2 ** 3 and ****", [], []),
            ("*(**a**)*", ["a"], ["(**a**)"]),
        ] as [(String, [String], [String])] {
            XCTAssertEqual(styledText(.strong, in: line), bold, line)
            XCTAssertEqual(styledText(.emphasis, in: line), italic, line)
        }
        XCTAssertEqual(elements(of: .strong, in: "a ***both***"), ["***both***"], "The six stars show and hide together.")
        XCTAssertEqual(elements(of: .emphasis, in: "a ***both***"), ["***both***"])
    }

    func testEmphasisPairsAroundEmojiEscapesAddressesTagsAndUnfinishedMarkers() {
        for (line, bold, italic) in [
            ("🎉 **👨‍👩‍👧 é** and *e\u{301}*!", ["👨‍👩‍👧 é"], ["e\u{301}"]),
            (#"\*a* and \**b*"#, [], ["b"]),
            ("**still typing", [], []),
            ("**still typing before **bold**", ["bold"], []),
            ("https://example.org/a*b*c_d_e and *real*", [], ["real"]),
            (#"<a title="2*3*4">link</a> and <b>*x*</b>"#, [], ["x"]),
        ] as [(String, [String], [String])] {
            XCTAssertEqual(styledText(.strong, in: line), bold, line)
            XCTAssertEqual(styledText(.emphasis, in: line), italic, line)
        }
    }

    /// Every delimiter of a long line finds its own pair, however many stand open before it.
    func testThousandsOfNestedDelimitersPairInTheirOrder() {
        let depth = 2_000
        let line = String(repeating: "*a ", count: depth) + String(repeating: "b* ", count: depth)
        let elements = MarkdownEmphasisSyntax.elements(in: line as NSString, range: NSRange(location: 0, length: line.utf16.count))
        XCTAssertEqual(elements.count, depth)
        XCTAssertEqual(elements.first?.range, NSRange(location: 0, length: line.utf16.count - 1))
        XCTAssertEqual(elements.last?.range, NSRange(location: 3 * (depth - 1), length: 5))
    }

    func testAdjacentElementsKeepTheirOwnRanges() {
        let line = "**a**`c`[[d]]==e=="
        XCTAssertEqual(elements(of: .strong, in: line), ["**a**"])
        XCTAssertEqual(elements(of: .inlineCode, in: line), ["`c`"])
        XCTAssertEqual(elements(of: .link, in: line), ["[[d]]"])
        XCTAssertEqual(elements(of: .highlight, in: line), ["==e=="])
    }

    /// Ranges count UTF-16 units: an emoji is two or more, and right-to-left text keeps
    /// its stored order.
    func testElementRangesInEmojiAndRightToLeftText() {
        let line = "👍🏽 **غامق 🎉** و [[ملاحظة|اسم]] ثم ==مميز== 👨‍👩‍👧 *مائل*"
        XCTAssertEqual(styledText(.strong, in: line), ["غامق 🎉"])
        XCTAssertEqual(elements(of: .strong, in: line), ["**غامق 🎉**"])
        XCTAssertEqual(styledText(.link, in: line), ["اسم"])
        XCTAssertEqual(elements(of: .link, in: line), ["[[ملاحظة|اسم]]"])
        XCTAssertEqual(elements(of: .highlight, in: line), ["==مميز=="])
        XCTAssertEqual(elements(of: .emphasis, in: line), ["*مائل*"])
        XCTAssertEqual(styledText(.concealableMarker, in: line), ["[[ملاحظة|", "]]", "**", "**", "*", "*", "==", "=="])
    }

    func testElementsInHeadingsListsAndQuotesStartAfterTheLineMarkers() {
        let note = "# A **bold** heading\n- item with [[link]]\n> quote with ==mark==\n1. *first*\n"
        XCTAssertEqual(elements(of: .strong, in: note), ["**bold**"])
        XCTAssertEqual(elements(of: .link, in: note), ["[[link]]"])
        XCTAssertEqual(elements(of: .highlight, in: note), ["==mark=="])
        XCTAssertEqual(elements(of: .emphasis, in: note), ["*first*"])
    }
}
