import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class MentionTests: XCTestCase {
    private func mentioned(_ names: [String], in text: String) -> [String] {
        Mentions.unlinkedMentions(of: names, in: text).map { range in (text as NSString).substring(with: range) }
    }

    func testFindsPlainMentionsAsWholeWordsIgnoringCase() {
        XCTAssertEqual(mentioned(["Zebra note"], in: "A zebra note here. Zebra Note there. Zebra notes are not it, nor zebra notebook."),
                       ["zebra note", "Zebra Note"])
        XCTAssertEqual(mentioned(["Café"], in: "Meet at the cafe, or the CAFÉ."), ["cafe", "CAFÉ"], "Accents are ignored, as in Obsidian.")
    }

    /// Nothing was a mention in a text written without spaces between its words, where Obsidian finds them.
    func testFindsNamesInScriptsWrittenWithoutSpaces() {
        XCTAssertEqual(mentioned(["学习"], in: "我学习编程，学习。"), ["学习", "学习"])
        XCTAssertEqual(mentioned(["東京"], in: "明日は東京に行く"), ["東京"])
        XCTAssertEqual(mentioned(["Python"], in: "我用Python写程序, not Pythonic"), ["Python"])
        // Another tone mark is another word: ไม้ is wood, ไม่ is not.
        XCTAssertEqual(mentioned(["ไม้"], in: "ไม่มีต้นไม้"), ["ไม้"])
    }

    func testMoneyIsNoFormula() {
        XCTAssertEqual(mentioned(["Zebra"], in: "It costs $5 for Zebra and $6 for food, but $Zebra$ is math and $x + Zebra$ too."), ["Zebra"])
    }

    /// Nothing below a formula that opens or closes beside other text was found.
    func testAFormulaBesideOtherTextEndsWhereItIsClosed() {
        for formula in ["Zebra $$\nx Zebra\n$$ y", "$$ Zebra\nx Zebra $$ Zebra", "Zebra `$$` b"] {
            XCTAssertEqual(mentioned(["Zebra"], in: formula + "\n\nZebra"), ["Zebra", "Zebra"], formula)
        }
        XCTAssertEqual(mentioned(["Zebra"], in: "$$ Zebra $$\n\n```\n$$\n```\nZebra $$ x"), ["Zebra"])
    }

    func testSkipsLinksCodeTagsAndOtherMarkup() {
        let text = """
            ---
            aliases: [Zebra]
            ---
            [[Zebra]] and ![[Zebra.png]] and [Zebra](Zebra.md) and `Zebra` and #Zebra and https://example.com/Zebra
            %% Zebra %% and $Zebra$ and <span>Zebra</span>
            ```
            Zebra
            ```
            $$
            Zebra
            $$
            The Zebra is here.
            """
        let mentions = Mentions.unlinkedMentions(of: ["Zebra"], in: text)
        XCTAssertEqual(mentions.count, 2, "Only the text between the span tags and the last line.")
        XCTAssertEqual(mentions.map { range in (text as NSString).substring(with: range) }, ["Zebra", "Zebra"])
        XCTAssertEqual(mentions.last.map { range in (text as NSString).substring(to: range.location).hasSuffix("The ") }, true)
    }

    /// A line of thousands of `<!--` without a `-->` held the app: it was read again to its end from each of them.
    func testLinksAndTagsNeverClosedAreReadOnce() {
        for repeated in ["<!--", "[[", "[a](", "![[a|", "A"] {
            ScalingChecks.assertScalesLinearly(smallSize: 2_000, largeSize: 8_000, "mentions beside \(repeated)") { count in
                XCTAssertEqual(mentioned(["Zebra"], in: String(repeating: repeated, count: count) + "\nZebra <b>Zebra</b> [Zebra](a.md)"), ["Zebra", "Zebra"])
            }
        }
        XCTAssertEqual(mentioned(["Zebra"], in: "Zebra [a [[Zebra]] ![Zebra](a.png) [Zebra](b 1http://Zebra"), ["Zebra", "Zebra"])
    }

    func testPrefersTheLongestNameWhereNamesOverlap() {
        XCTAssertEqual(mentioned(["Zebra", "Zebra note"], in: "Zebra note, then Zebra."), ["Zebra note", "Zebra"])
    }

    func testFindsLinksThatCouldNameTheNote() throws {
        let text = "[[Zebra note]], [[Folder/Zebra note#Head|shown]], [z](Folder/Zebra%20note.md), [[Zebra]], ![[Zebra note]], [[Other]], [x](https://zebra note)"
        let links = try Mentions.linkCandidates(in: text, names: ["Zebra note", "Zebra"])
        XCTAssertEqual(links.map(\.target), ["Zebra note", "Folder/Zebra note#Head", "Folder/Zebra%20note.md", "Zebra", "Zebra note"],
                       "Web links are left out; aliases and embeds count.")
    }

    func testLinkingAMentionKeepsItsWords() {
        let text = "See zebra note today."
        let range = (text as NSString).range(of: "zebra note")
        let edit = Mentions.linkingEdit(mention: range, in: text, linkTarget: "Zebra note", usesWikilinks: true, markdownDestination: "Zebra%20note.md")
        XCTAssertEqual((text as NSString).replacingCharacters(in: edit.range, with: edit.replacement), "See [[Zebra note|zebra note]] today.")
        let exact = "See Zebra note today."
        let exactEdit = Mentions.linkingEdit(mention: (exact as NSString).range(of: "Zebra note"), in: exact, linkTarget: "Zebra note", usesWikilinks: true, markdownDestination: "")
        XCTAssertEqual(exactEdit.replacement, "[[Zebra note]]")
        let markdown = Mentions.linkingEdit(mention: range, in: text, linkTarget: "Zebra note", usesWikilinks: false, markdownDestination: "Zebra%20note.md")
        XCTAssertEqual(markdown.replacement, "[zebra note](Zebra%20note.md)")
    }

    func testLinkingAMentionInATableRowKeepsTheRowsCells() throws {
        func linking(_ words: String, in text: String) throws -> String {
            let range = try XCTUnwrap(Mentions.unlinkedMentions(of: ["Zebra note"], in: text).first)
            XCTAssertEqual((text as NSString).substring(with: range), words)
            let edit = Mentions.linkingEdit(mention: range, in: text, linkTarget: "Zebra note", usesWikilinks: true, markdownDestination: "")
            return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        }
        let table = "| Animal | Page |\n| --- | --- |\n| zebra note | 12 |"
        let linkedTable = try linking("zebra note", in: table)
        XCTAssertEqual(linkedTable, "| Animal | Page |\n| --- | --- |\n| [[Zebra note\\|zebra note]] | 12 |")
        XCTAssertEqual(MarkdownTable.parse(linkedTable)?.rows.map(\.count), [2, 2])
        XCTAssertEqual(try NoteLinkScanner.links(in: linkedTable).map { link in WikiLinkResolver.pathPart(link.target) }, ["Zebra note"])
        XCTAssertEqual(try linking("Zebra note", in: "| Zebra note | 12 |"), "| [[Zebra note]] | 12 |")
    }

    func testExcerptsMarkTheRange() {
        let text = "Intro line\nA long line where the Zebra note is mentioned somewhere in the middle of it.\n" as NSString
        let range = text.range(of: "Zebra note")
        let match = SearchExcerpts.excerpt(around: range, in: text)
        XCTAssertEqual(match.location, range.location)
        let highlighted = try? XCTUnwrap(match.highlightedRanges.first)
        XCTAssertEqual(highlighted.map { highlight in (match.excerpt as NSString).substring(with: NSRange(location: highlight.lowerBound, length: highlight.count)) }, "Zebra note")
    }
}
