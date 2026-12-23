import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

/// Source ranges, exclusions and bounded work in `MarkdownSemantics.parse`.
final class CoreSemanticsParseTests: XCTestCase {
    /// The source text each link's range covers, in order.
    private func linkTexts(in source: String) throws -> [String] {
        try MarkdownSemantics.parse(source).links.map { link in (source as NSString).substring(with: link.range) }
    }

    func testWindowsLineEndingsKeepEveryMarkdownLinkRange() throws {
        let source = "[b](Old.md) x\r\n[a](Old.md)\r\n`[[Old]]` in code\r\n"
        XCTAssertEqual(try linkTexts(in: source), ["[b](Old.md)", "[a](Old.md)"], "The wikilink inside code is text.")
        let lineFeedSource = source.replacingOccurrences(of: "\r\n", with: "\n")
        XCTAssertEqual(try linkTexts(in: lineFeedSource), ["[b](Old.md)", "[a](Old.md)"])
    }

    func testWindowsLineEndingsKeepCodeExcluded() throws {
        let semantics = try MarkdownSemantics.parse("Text [[L]] #t\r\n`[[C]] #c` [[D]]")
        XCTAssertEqual(semantics.links.map(\.target), ["L", "D"])
        XCTAssertEqual(semantics.tags, ["t"])
        XCTAssertEqual(try MarkdownSemantics.parse("a\r\n```\r\n[[InCode]] #code\r\n```\r\n[[After]]").links.map(\.target), ["After"])
        let withFrontmatter = "---\r\ntags: [x]\r\n---\r\nIntro\r\n`[[C]]` then [m](M.md)\r\n"
        XCTAssertEqual(try linkTexts(in: withFrontmatter), ["[m](M.md)"])
    }

    /// Code by its indentation holds no tags and links, in a list and a callout as outside them; a paragraph that goes on in an
    /// item is text. The plugin runtime's own reading has the same cases in `metadata-cache.test.js`.
    func testCodeMarkedByFourSpacesHoldsNoTagsAndLinks() throws {
        let sources = ["Text #kept\n\n    #include [[NotALink]]\n\n\t- x #nottag",
                       "- step\n\n      #nottag [[NotALink]]\n\n  more #kept",
                       "1. step\n\n        #nottag\n\n    more #kept",
                       "- a\n\t- b #kept\n\n\t\t\t#nottag",
                       "-     #nottag\n- b #kept",
                       "> [!note] Title\n> - a\n>\n>       #nottag\n>\n>     more #kept",
                       "Text[^1]\n\n[^1]: note\n\n    more #kept\n\n        #nottag",
                       "- a\ngoes on\n\n    more #kept\n\n      #nottag",
                       "- a\n\n\tmore #kept",
                       "- a\n    - b\n        - c\n\n            more #kept",
                       "Text\n    goes on #kept"]
        for source in sources {
            let semantics = try MarkdownSemantics.parse(source)
            XCTAssertEqual(semantics.tags, ["kept"], source.debugDescription)
            XCTAssertEqual(semantics.links.map(\.target), [], source.debugDescription)
        }
    }

    func testOldMacLineEndingsAreLineBreaks() throws {
        XCTAssertEqual(try linkTexts(in: "[a](x.md)\r\r[b](y.md) and `[[C]]`"), ["[a](x.md)", "[b](y.md)"])
    }

    func testIndentedContinuationLinesKeepExactRanges() throws {
        XCTAssertEqual(try linkTexts(in: "Some paragraph\n  continued with [Other](Other.md) here.\n"), ["[Other](Other.md)"])
        XCTAssertEqual(try linkTexts(in: "first\n\tsee [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "- item\n\tcontinued [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "- item\n    continued [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "> quote\n>   continued [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "> quote\n   lazily [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "> - item\n>   more [x](y.md)\n> > nested\n> >  deeper ![i](i.png)"), ["[x](y.md)", "![i](i.png)"])
        XCTAssertEqual(try linkTexts(in: "  indented start [a](a.md)\n    é then ü [b](b.md) 😀 [c](c.md)"), ["[a](a.md)", "[b](b.md)", "[c](c.md)"])
        XCTAssertEqual(try linkTexts(in: "Title [a](a.md)\n  under [b](b.md)\n---"), ["[a](a.md)", "[b](b.md)"], "A setext heading's second line.")
    }

    func testLinksSpanningLinesAndCodeOnContinuationLines() throws {
        XCTAssertEqual(try linkTexts(in: "Start [a\n   b](c.md) end"), ["[a\n   b](c.md)"])
        XCTAssertEqual(try MarkdownSemantics.parse("text\n  `[[Code]]` [[Real]]\r\n   <a title=\"[[Html]]\">x</a>").links.map(\.target), ["Real"])
    }

    func testEscapedAndDoubledEmbedMarkersStillLink() throws {
        let escaped = try MarkdownSemantics.parse("\\![[E]]")
        XCTAssertEqual(escaped.links.map(\.target), ["E"])
        XCTAssertEqual(escaped.links.first?.isEmbed, false)
        XCTAssertEqual(try linkTexts(in: "\\![[E]]"), ["[[E]]"])
        let doubled = try MarkdownSemantics.parse("!![[E]]")
        XCTAssertEqual(doubled.links.first?.isEmbed, true)
        XCTAssertEqual(try linkTexts(in: "!![[E]]"), ["![[E]]"])
        XCTAssertTrue(try MarkdownSemantics.parse("\\[[E]]").links.isEmpty, "An escaped bracket is text.")
        XCTAssertEqual(try MarkdownSemantics.parse("\\\\![[E]]").links.first?.isEmbed, true, "An escaped backslash leaves the embed.")
    }

    func testEmojiTagsKeepSkinToneModifiers() throws {
        XCTAssertEqual(try MarkdownSemantics.parse("Great #👍🏽 work").tags, ["👍🏽"])
        XCTAssertTrue(TagSyntax.isValidTag("👍🏽"))
        XCTAssertTrue(TagSyntax.isValidTag("🏴\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"), "A subdivision flag.")
        XCTAssertEqual(try MarkdownSemantics.parse("#tag^block").tags, ["tag"], "Other modifier symbols still end a tag.")
    }

    /// HUNT-333: the colour of the Colors plugin's markup became a tag in the graph and the tags view.
    func testTheColorsPluginsHexColorIsNoTag() throws {
        let text = "Colours: ~={#e93147}red text=~ and ~={#08b94e}green **bold** text=~, with a #real tag."
        XCTAssertEqual(try MarkdownSemantics.parse(text).tags, ["real"])
        XCTAssertEqual(try MarkdownSemantics.parse("{#heading-id} and ={#x}").tags, ["heading-id", "x"], "Only the Colors marker `~={` leaves its `#` alone.")
    }

    func testAliasBombInFrontmatterIsRefusedQuickly() throws {
        var lines = ["a0: &a0 [x, x, x, x, x, x, x, x, x, x]"]
        for level in 1...9 { lines.append("a\(level): &a\(level) [" + Array(repeating: "*a\(level - 1)", count: 10).joined(separator: ", ") + "]") }
        let source = "---\n" + lines.joined(separator: "\n") + "\ntags: [kept]\n---\nBody [[Link]]\n"
        let start = Date()
        let semantics = try MarkdownSemantics.parse(source)
        XCTAssertLessThan(Date().timeIntervalSince(start), HangGuard.seconds, "The expansion stops at the node budget, not after minutes.")
        XCTAssertTrue(semantics.tags.isEmpty, "Properties that would expand without bound are not read.")
        XCTAssertEqual(semantics.links.map(\.target), ["Link"], "The body is still indexed.")
    }

    func testOrdinaryAliasesInFrontmatterStillWork() throws {
        let semantics = try MarkdownSemantics.parse("---\nshared: &shared [fiction, classic]\ntags: *shared\naliases: [Book]\n---\nBody\n")
        XCTAssertEqual(semantics.tags, ["classic", "fiction"])
        XCTAssertEqual(semantics.aliases, ["Book"])
    }

    /// HUNT-687: Obsidian reads both properties whatever their capitals.
    func testTagsAndAliasesAreReadWhateverTheirCapitals() throws {
        let semantics = try MarkdownSemantics.parse("---\nTags: [fiction, classic]\nALIASES: Book\n---\nBody\n")
        XCTAssertEqual(semantics.tags, ["classic", "fiction"])
        XCTAssertEqual(semantics.aliases, ["Book"])
        let written = try MarkdownSemantics.parse("---\nTags: [other]\ntags: [usual]\nAlias: Second\n---\nBody\n")
        XCTAssertEqual(written.tags, ["usual"], "The usual spelling leads.")
        XCTAssertEqual(written.aliases, ["Second"])
    }

    /// Read as YAML 1.1, the date was left out and the others were false, 7, 750 and 1.1.
    func testAliasesAndTagsAreReadAsTheyAreWritten() throws {
        let semantics = try MarkdownSemantics.parse("""
        ---
        aliases:
          - 2026-12-22
          - No
          - 007
          - 12:30
          - 1.10
          - null
          -
          - "null"
          - ""
          - " Book "
        tags: [on, 2026-12-22, 0100]
        ---
        """)
        XCTAssertEqual(semantics.aliases, ["2026-12-22", "No", "007", "12:30", "1.10", "null", "Book"],
                       "An item without a value is none; `null` in quotes is text; spaces around an alias are no part of it.")
        XCTAssertEqual(semantics.tags, ["0100", "2026-12-22", "on"])
        XCTAssertEqual(try MarkdownSemantics.parse("---\nalias: 2026-12-22\ntags: ~\n---\n").aliases, ["2026-12-22"])
    }

    func testLinkDenseNotesKeepEveryLinkAndTag() throws {
        let source = (0..<3_000).map { index in "Line \(index) [[Note \(index)]] #tag\(index) `[[Code \(index)]] #code` [m](m\(index).md)" }.joined(separator: "\r\n")
        let semantics = try MarkdownSemantics.parse(source)
        XCTAssertEqual(semantics.links.count, 6_000)
        XCTAssertEqual(semantics.tags.count, 3_000)
        XCTAssertEqual((source as NSString).substring(with: try XCTUnwrap(semantics.links.last).range), "[m](m2999.md)")
    }

    /// Every Markdown link range, in notes mixing line endings, quotes, lists, tabs,
    /// lazy continuation lines and multi-byte text, covers exactly `[label](target)`.
    func testMarkdownLinkRangesCoverTheirSourceInVariedNotes() throws {
        var generator = ParseTestGenerator(seed: 7)
        let prefixes = ["", "  ", "\t", "    ", "> ", ">  ", "> > ", "- ", "  - ", "1. ", "> - ", "   ", " ", ">\t", "-\t", "# ", "| ", "\t\t", ">> ", "* > ", "2) \t"]
        let words = ["text", "é", "😀", "ü ö", "**b**", "*i*", "`c`", "[[W]]", "#tag", "<b>", "x", "\t", "|", "\\", "---", "==="]
        for _ in 0..<1_500 {
            let lineBreak = ["\n", "\r\n", "\r"][generator.index(below: 3)]
            var lines: [String] = []
            var linkCount = 0
            for _ in 0..<(1 + generator.index(below: 6)) {
                var line = prefixes[generator.index(below: prefixes.count)]
                for _ in 0..<generator.index(below: 5) {
                    if generator.index(below: 2) == 0 {
                        line += (generator.index(below: 2) == 0 ? "!" : "") + "[l \(words[generator.index(below: words.count)])](d\(linkCount).md) "
                        linkCount += 1
                    } else {
                        line += words[generator.index(below: words.count)] + " "
                    }
                }
                lines.append(line)
            }
            let source = lines.joined(separator: lineBreak)
            for link in try MarkdownSemantics.parse(source).links where !link.isWiki {
                let linkText = (source as NSString).substring(with: link.range)
                XCTAssertTrue((linkText.hasPrefix("[") || linkText.hasPrefix("![")) && linkText.hasSuffix("(\(link.target))"), "\(source.debugDescription): \(linkText.debugDescription)")
            }
        }
    }
}

/// A small deterministic generator, so the varied notes are the same on every run.
private struct ParseTestGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func index(below count: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(count))
    }
}

extension CoreSemanticsParseTests {
    func testLinesContinuingACodeSpanOrTagKeepExactRanges() throws {
        XCTAssertEqual(try linkTexts(in: "a `b\nc` [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "a `b\n  c` [x](y.md) [[W]]"), ["[x](y.md)", "[[W]]"])
        XCTAssertEqual(try linkTexts(in: "> a `b\n> c` [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "[a\n](x.md) b [c](d.md)"), ["[a\n](x.md)", "[c](d.md)"])
        XCTAssertEqual(try linkTexts(in: "t\n  [u\nv](w.md) [z](z.md)"), ["[u\nv](w.md)", "[z](z.md)"])
        XCTAssertEqual(try linkTexts(in: "a <span\n  x=1> [x](y.md)"), ["[x](y.md)"])
    }
}

extension CoreSemanticsParseTests {
    /// cmark leaves the line number unchanged at a backslash hard break and at a break
    /// inside a link's destination or title; the columns run on across the break.
    func testHardBreaksAndMultiLineLinksKeepExactRanges() throws {
        XCTAssertEqual(try linkTexts(in: "hard  \n   [x](x.md) and\\\n [y](y.md)"), ["[x](x.md)", "[y](y.md)"])
        XCTAssertEqual(try linkTexts(in: "a [b](c.md\n'x') d\\\ne [f](f.md)\ng [h](h.md)"), ["[b](c.md\n'x')", "[f](f.md)", "[h](h.md)"])
        XCTAssertEqual(try linkTexts(in: "> a\\\n> b [x](x.md)\n> c [y](y.md)"), ["[x](x.md)", "[y](y.md)"])
        XCTAssertEqual(try linkTexts(in: "- a\\\n  b [x](x.md)\n  c [y](y.md)"), ["[x](x.md)", "[y](y.md)"])
        XCTAssertEqual(try linkTexts(in: "x\r\ny\\\r\nz [a](a.md)\r\n  w [b](b.md)"), ["[a](a.md)", "[b](b.md)"], "A CRLF break counts once.")
        XCTAssertEqual(try linkTexts(in: "[a](b.md\r\n  \"t\") [c](c.md)\r\nnext [d](d.md)"), ["[a](b.md\r\n  \"t\")", "[c](c.md)", "[d](d.md)"])
        XCTAssertEqual(try linkTexts(in: "x\ry\\\rz [a](a.md)\r  w [b](b.md)"), ["[a](a.md)", "[b](b.md)"])
    }

    /// The end of a code span or HTML tag that spans lines is counted from its last line's
    /// start, without the paragraph's first column.
    func testCodeAndHTMLSpanningLinesInsideContainersKeepExactRanges() throws {
        XCTAssertEqual(try linkTexts(in: "> a `b\n> c` [x](y.md) `[[C]]` [[W]]"), ["[x](y.md)", "[[W]]"])
        XCTAssertEqual(try linkTexts(in: "- a ``b\n  c`` [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "- a <span\n  x=1> [x](y.md)"), ["[x](y.md)"])
        XCTAssertEqual(try linkTexts(in: "a <span\r\n  x=1> [x](y.md)"), ["[x](y.md)"])
    }

    /// cmark drops a leading link reference definition from its paragraph's positions, which
    /// the converter does not model: such a range is left empty rather than pointing at other
    /// text, and code in the paragraph is still excluded.
    /// A paragraph that starts with a link definition had no sure places for its links, nor for the definition (HUNT-947).
    func testLinksInAParagraphThatStartsWithADefinitionAreFound() throws {
        let notes: [(note: String, links: [String])] = [
            ("[r]: R.md 'Title'\n[s]: <S 1.md>\nsee [a][r], [b][s] and [t](T.md)\nmore [u](U.md)", ["[r]: R.md", "[s]: <S 1.md>", "[a][r]", "[b][s]", "[t](T.md)", "[u](U.md)"]),
            ("Text [t](T.md)\n\n> [r]: R.md\n> [a][r] [u](U.md)", ["[t](T.md)", "[r]: R.md", "[a][r]", "[u](U.md)"]),
            ("[r]: R.md\n| [a][r] | [h](H.md) |\n| --- | --- |\n| [c](C.md) | 1 |", ["[r]: R.md", "[a][r]", "[h](H.md)", "[c](C.md)"]),
            ("[r]: R.md\n\"Title\"\n\n[a][r]", ["[r]: R.md", "[a][r]"]),
            ("[r]: no definition\nas [the\ntext](T.md) shows", ["[the\ntext](T.md)"]),
        ]
        for (note, links) in notes {
            for text in [note, note.replacingOccurrences(of: "\n", with: "\r\n")] {
                let found = try NoteLinkScanner.links(in: text).map { link in (text as NSString).substring(with: link.range).replacingOccurrences(of: "\r\n", with: "\n") }
                XCTAssertEqual(found, links, text.debugDescription)
            }
        }
    }

    /// A link after a `\|` in its cell had no place in the note, so a rename left it, a picture's size included (HUNT-947).
    func testLinksPastAnEscapedPipeInATableAreFound() throws {
        let row = "| ![Plot\\|300](Plot.png) ![Plot\\|300](Plot.png) | [[Note\\|name]] [t](T.md) `a\\|b` [t](T.md) | [x](X.md) |"
        let note = "| a | b | c |\n| --- | --- | --- |\n\(row)"
        let links = try MarkdownSemantics.parse(note).links.map { link in (note as NSString).substring(with: link.range) }
        XCTAssertEqual(links, ["![Plot\\|300](Plot.png)", "![Plot\\|300](Plot.png)", "[[Note\\|name]]", "[t](T.md)", "[t](T.md)", "[x](X.md)"])
    }

    /// The links of a paragraph with a table right under it were missing, so a rename left them broken (HUNT-947).
    func testLinksRightAboveATableAndInItsHeaderAreFound() throws {
        let table = "| [h](H.md) | b |\n| --- | --- |\n| [c](C.md) | `[[Code]]` |"
        let notes = ["---\na: b\n---\nSee 😀 [t](T.md) `[[Code]]`\n\(table)\n\nand [e](E.md)\n\(table)\n[[After]]",
                     "- See [t](T.md)\n  " + table.replacingOccurrences(of: "\n", with: "\n  "),
                     "> [t](T.md)\n> " + table.replacingOccurrences(of: "\n", with: "\n> ")]
        let expected = [["[t](T.md)", "[h](H.md)", "[c](C.md)", "[e](E.md)", "[h](H.md)", "[c](C.md)", "[[After]]"],
                        ["[t](T.md)", "[h](H.md)", "[c](C.md)"], ["[t](T.md)", "[h](H.md)", "[c](C.md)"]]
        for (note, written) in zip(notes, expected) {
            for text in [note, note.replacingOccurrences(of: "\n", with: "\r\n")] {
                let semantics = try MarkdownSemantics.parse(text)
                XCTAssertEqual(semantics.links.map { link in (text as NSString).substring(with: link.range) }, written)
                XCTAssertTrue(text.hasSuffix(semantics.body), "The note's own text is kept")
            }
        }
    }

    /// Such a table whose lines leave their quote or list, or whose rows are indented differently, still hid the links above it.
    func testLinksAboveATableWhoseLinesStandDifferentlyAreFound() throws {
        let links = ["[t](T.md)", "[h](H.md)", "[c](C.md)"]
        let notes = ["text [t](T.md)\n  | [h](H.md) |\n| --- |\n | [c](C.md) |", "text [t](T.md)\n     | [h](H.md) |\n| --- |\n   | [c](C.md) |",
                     "text [t](T.md)\n\t| [h](H.md) |\n\t| --- |\n\t| [c](C.md) |", "> a\nlazy [t](T.md)\n> | [h](H.md) |\n> | --- |\n> | [c](C.md) |",
                     "> text [t](T.md)\n> | [h](H.md) |\n> | --- |\n| [c](C.md) |", "- a\nlazy [t](T.md)\n  | [h](H.md) |\n  | --- |\n   | [c](C.md) |",
                     "- a\n\t- text [t](T.md)\n\t  | [h](H.md) |\n\t  | --- |\n\t  | [c](C.md) |"]
        for note in notes { XCTAssertEqual(try linkTexts(in: note), links, note) }
        XCTAssertEqual(try linkTexts(in: "text `[[A]]` [t](T.md)\n   | [h](H.md) `[[B]]` |\n| --- |\n | `[x](X.md)` [c](C.md) |"), links, "Links in code are text")
    }

    /// References have a place too, so a rename follows them, and a list item's definition is rewritten like any other.
    func testReferencesAndDefinitionsInQuotesAndListsAreFound() throws {
        for (note, links) in [("> [r]: R.md\n[t](T.md) [a][r]", ["[r]: R.md", "[t](T.md)", "[a][r]"]), ("- [r]: R.md\n  [t](T.md) [a][r]", ["[r]: R.md", "[t](T.md)", "[a][r]"]),
                              ("- [r]: R.md\n  | [r][] |\n  | --- |\n  | ![r] |", ["[r]: R.md", "[r][]", "![r]"])] {
            XCTAssertEqual(try NoteLinkScanner.links(in: note).map { link in (note as NSString).substring(with: link.range) }, links, note)
        }
    }

    /// A rename leaves a link without a place as it is, so this one broke when its title stood on a line written less far in.
    func testALinkWhoseTitleIsOnTheNextLineHasItsPlace() throws {
        for lineBreak in ["\n", "\r\n"] {
            for (note, link) in [("- see [t](T.md\n\"title\") now", "[t](T.md\n\"title\")"), ("> see [t](T.md\n 'title'\n) now", "[t](T.md\n 'title'\n)")] {
                let text = note.replacingOccurrences(of: "\n", with: lineBreak)
                XCTAssertEqual(try linkTexts(in: text), [link.replacingOccurrences(of: "\n", with: lineBreak)], text)
            }
        }
    }

    /// In a quote the next line starts with `>`. Such a link had no place, and a rename refused to change any link of its note.
    func testALinkInAQuoteWhoseAddressIsOnTheNextLineHasItsPlace() throws {
        XCTAssertEqual(try linkTexts(in: "> see [t](\n> T.md) now"), ["[t](\n> T.md)"])
        XCTAssertEqual(try linkTexts(in: "> - see [t](\n>   T.md\n>   \"title\") now"), ["[t](\n>   T.md\n>   \"title\")"])
        XCTAssertEqual(try linkTexts(in: "see [t](\n> T.md) now"), [], "The second line starts a quote.")
        XCTAssertEqual(LinkRewriter.replacingPath(inLinkText: "[t](\n> T.md 'title')", isWiki: false, newPathPart: "New.md"), "[t](\n> New.md 'title')")
    }

    func testEveryLinkAroundTablesInVariedNotesHasItsPlace() throws {
        var generator = ParseTestGenerator(seed: 38)
        let prefixes = ["", "", " ", "   ", "     ", "\t", "> ", ">", "- ", "  ", "> - "]
        for _ in 0..<1_500 {
            var linkCount = 0
            func link() -> String { linkCount += 1; return "[l](d\(linkCount).md)" }
            let lines = (0..<(2 + generator.index(below: 7))).map { _ in
                let content = switch generator.index(below: 5) {
                case 0: "| --- |"
                case 1, 2: "| \(link()) `c` |"
                case 3: "text \(link()) `[l](code.md)`"
                default: ""
                }
                return prefixes[generator.index(below: prefixes.count)] + content
            }
            let note = lines.joined(separator: "\n")
            for link in try MarkdownSemantics.parse(note).links {
                XCTAssertEqual((note as NSString).substring(with: link.range), "[l](\(link.target))", note.debugDescription)
                XCTAssertNotEqual(link.target, "code.md", note.debugDescription)
            }
        }
    }

    /// An empty line once put in for the parser ended the quote or the HTML, or made code of the line under it.
    func testAnEmptyLinePutInForTheParserMakesNoLinksOfCodeAndNoCodeOfLinks() throws {
        for note in ["> ```\n> text\n> | a [x](y.md) |\n> |---|\n> ```", "> ~~~\n>\n> [r]: x\n> [a](b.md)\n> ~~~",
                     "- <div>\n  text\n  | [x](y.md) |\n  | --- |"] {
            XCTAssertEqual(try linkTexts(in: note), [], note)
        }
        XCTAssertEqual(try linkTexts(in: "text\n    | [[W]] |\n| --- |"), ["[[W]]"])
        XCTAssertEqual(try linkTexts(in: "- text\n  | [x](y.md) |\n  | --- |\n\n```\ncode\n```\ntext [t](T.md)\n| [h](H.md) |\n| --- |"),
                       ["[x](y.md)", "[t](T.md)", "[h](H.md)"])
    }

    /// The note `text` once the file that its links write as `path` has a new name.
    private func text(_ text: String, renaming path: String, to newPath: String) throws -> String {
        let replacements = try NoteLinkScanner.links(in: text).filter { link in link.length > 0 && LinkRewriter.writtenPath(of: link) == path }.compactMap { link in
            LinkRewriter.replacingPath(inLinkText: (text as NSString).substring(with: link.range), isWiki: link.isWiki, newPathPart: newPath).map { newText in
                (range: link.range, text: newText)
            }
        }
        return LinkRewriter.applying(replacements, to: text)
    }

    /// The parser places the link around a picture on a part of it here, `[i](A.png)](B.md)`: a rename of B wrote its name into
    /// the picture's address.
    func testARenameInAMisplacedLinkedPictureLeavesThePictureAlone() throws {
        for note in ["| a |\n| --- |\n   | [![i](A.png)](B.md) |", "| a |\n| --- |\n  | x\\|y [![i](A.png)](B.md) |", "text\n | [![i](A.png)](B.md) |\n| --- |"] {
            XCTAssertEqual(try text(note, renaming: "B.md", to: "New.md"), note.replacingOccurrences(of: "B.md", with: "New.md"), note)
            XCTAssertEqual(try text(note, renaming: "A.png", to: "New.png"), note.replacingOccurrences(of: "A.png", with: "New.png"), note)
        }
    }

    func testMisplacedLinksWithoutTextAndAddressesInAngleBracketsHaveTheirPlace() throws {
        XCTAssertEqual(try linkTexts(in: "> a\n>  |b [](T.md)|\n> |:-:|"), ["[](T.md)"])
        XCTAssertEqual(try linkTexts(in: "[r]: R.md\n<https://e.org/x> and [t](T.md)"), ["<https://e.org/x>", "[t](T.md)"])
        XCTAssertEqual(try linkTexts(in: "text <https://e.org/x>\n| <https://e.org/y> |\n| --- |"), ["<https://e.org/x>", "<https://e.org/y>"])
    }

    /// Two definitions of one label: the parser takes one of them, which a rename has to follow.
    func testAReferenceWithSeveralDefinitionsFollowsTheOneItLeadsTo() throws {
        let note = "[r]: First.md\n[r]: Second.md\n[a][r]"
        XCTAssertEqual(try text(note, renaming: "First.md", to: "New.md"), "[r]: New.md\n[r]: Second.md\n[a][r]")
        XCTAssertEqual(try text(note, renaming: "Second.md", to: "New.md"), note, "No link leads there")
    }

    func testDefinitionsDeepInListItemsAreRewrittenAndIndentedCodeIsNot() throws {
        for note in ["1. a\n   - b\n\n     [r]: R.md\n\n     [x][r]", "- a\n\t- b\n\n\t  [r]: R.md\n\n[x][r]", "> 1. > [r]: R.md\n\n[x][r]"] {
            XCTAssertEqual(try text(note, renaming: "R.md", to: "New.md"), note.replacingOccurrences(of: "R.md", with: "New.md"), note)
        }
        for code in ["text\n\n    [r]: R.md", "- a\n\n      [r]: R.md", "-     [r]: R.md", "> \t\t[r]: R.md"] {
            XCTAssertEqual(try text("[r]: R.md\n\n[x][r]\n\n" + code, renaming: "R.md", to: "New.md"), "[r]: New.md\n\n[x][r]\n\n" + code)
        }
    }

    /// Reading took a time that grew with the square of the links in one table row: 28 seconds for these.
    func testARowOfThousandsOfLinksAndCodeSpansIsReadInOnePass() throws {
        let note = "| a |\n| --- |\n| x\\|y " + String(repeating: "`c` [l](N.md) ", count: 30_000) + "|"
        let clock = ContinuousClock()
        var linkCount = 0
        let duration = try clock.measure { linkCount = try MarkdownSemantics.parse(note).links.filter { link in link.length == 9 }.count }
        XCTAssertEqual(linkCount, 30_000)
        XCTAssertLessThan(duration, .seconds(15))
    }

    func testMisplacedLinkRangesAreEmptyRatherThanWrong() throws {
        let source = "[r]: r.md\ntext [x](x.md) `[[InCode]]`"
        let semantics = try MarkdownSemantics.parse(source)
        let link = try XCTUnwrap(semantics.links.first { link in link.target == "x.md" })
        XCTAssertTrue(link.length == 0 || (source as NSString).substring(with: link.range) == "[x](x.md)")
        XCTAssertFalse(semantics.links.contains { link in link.target == "InCode" }, "Code found from the text stays excluded.")
    }

    /// Notes with hard breaks, links and code spanning lines, and every line ending: each
    /// Markdown link's range covers exactly its source.
    func testMarkdownLinkRangesAreExactAcrossBreaksInVariedNotes() throws {
        var generator = ParseTestGenerator(seed: 11)
        let prefixes = ["", "  ", " ", "\t", "# ", "   "]
        let words = ["text", "é", "😀", "**b**", "`c`", "`multi\u{0}line`", "<b>", "<span\u{0}x=1>", "[[W]]", "#tag", "\\", "x", "*i\u{0}j*"]
        let lineEndings = ["", "\\", "  ", " "]
        for _ in 0..<1_500 {
            let lineBreak = ["\n", "\r\n", "\r"][generator.index(below: 3)]
            var lines: [String] = []
            var linkCount = 0
            for _ in 0..<(1 + generator.index(below: 6)) {
                var line = prefixes[generator.index(below: prefixes.count)]
                for _ in 0..<generator.index(below: 5) {
                    switch generator.index(below: 4) {
                    case 0: line += "[l w](d\(linkCount).md) "; linkCount += 1
                    case 1: line += "[l](d\(linkCount).md\u{0}\"title\") "; linkCount += 1
                    case 2: line += "![i](d\(linkCount).md) "; linkCount += 1
                    default: line += words[generator.index(below: words.count)] + " "
                    }
                }
                lines.append(line + lineEndings[generator.index(below: lineEndings.count)])
            }
            let source = lines.joined(separator: lineBreak).replacingOccurrences(of: "\u{0}", with: lineBreak)
            for link in try MarkdownSemantics.parse(source).links where !link.isWiki {
                let linkText = (source as NSString).substring(with: link.range)
                XCTAssertTrue((linkText.hasPrefix("[") || linkText.hasPrefix("![")) && linkText.hasSuffix(")") && linkText.contains(link.target),
                              "\(source.debugDescription): \(linkText.debugDescription)")
            }
        }
    }

    /// Where the converter cannot place a range exactly (lazy lines, reference definitions),
    /// a Markdown link's range is empty or exact, never other text.
    func testMarkdownLinkRangesAreExactOrEmptyInNestedNotes() throws {
        var generator = ParseTestGenerator(seed: 23)
        let prefixes = ["", "  ", "> ", "> > ", "- ", "  - ", "> - ", "   ", "[r]: r.md ", "1. ", ">\t", "\t"]
        let words = ["text", "é", "`c`", "`multi\u{0}line`", "<span\u{0}x=1>", "[[W]]", "\\", "x"]
        let lineEndings = ["", "\\", "  "]
        for _ in 0..<1_500 {
            let lineBreak = ["\n", "\r\n", "\r"][generator.index(below: 3)]
            var lines: [String] = []
            var linkCount = 0
            for _ in 0..<(1 + generator.index(below: 6)) {
                var line = prefixes[generator.index(below: prefixes.count)]
                for _ in 0..<generator.index(below: 5) {
                    switch generator.index(below: 3) {
                    case 0: line += "[l](d\(linkCount).md) "; linkCount += 1
                    case 1: line += "[l](d\(linkCount).md\u{0}\"title\") "; linkCount += 1
                    default: line += words[generator.index(below: words.count)] + " "
                    }
                }
                lines.append(line + lineEndings[generator.index(below: lineEndings.count)])
            }
            let source = lines.joined(separator: lineBreak).replacingOccurrences(of: "\u{0}", with: lineBreak)
            for link in try MarkdownSemantics.parse(source).links where !link.isWiki && link.length > 0 {
                let linkText = (source as NSString).substring(with: link.range)
                // "[r]" is a reference link to the definition's r.md.
                let isExact = link.target == "r.md" ? linkText == "[r]" : linkText.hasPrefix("[") && linkText.hasSuffix(")") && linkText.contains(link.target)
                XCTAssertTrue(isExact, "\(source.debugDescription): \(linkText.debugDescription)")
            }
        }
    }
}
