import XCTest
@testable import GraphiteCore

final class FootnoteTests: XCTestCase {
    func testParsesReferencesDefinitionsAndInlineFootnotes() {
        let text = """
            A claim[^source] and another^[Said in class.] and again[^source].
            `code[^x]` is not a reference.

            [^source]: The textbook, chapter 2.
                Continued on an indented line.
            [^unused]: Never referenced.
            """
        let (definitions, references) = Footnotes.parse(text)
        XCTAssertEqual(definitions.map(\.label), ["source", "unused"])
        XCTAssertEqual(definitions.first?.text, "The textbook, chapter 2.\nContinued on an indented line.")
        XCTAssertEqual(references.map { reference in reference.label ?? "inline" }, ["source", "inline", "source"])
        XCTAssertEqual(references[1].inlineText, "Said in class.")
    }

    func testNumbersFootnotesInOrderOfFirstReference() {
        let text = "B[^b] then A[^a] then ^[inline] then B again[^B].\n\n[^a]: Alpha\n[^b]: Beta\n[^c]: Unreferenced\n"
        let (prepared, notes) = Footnotes.preparedForReading(text) { number in "{\(number)}" }
        XCTAssertEqual(prepared, "B{1} then A{2} then {3} then B again{1}.\n\n")
        XCTAssertEqual(notes, [Footnotes.Note(number: 1, text: "Beta"), Footnotes.Note(number: 2, text: "Alpha"),
                               Footnotes.Note(number: 3, text: "inline"), Footnotes.Note(number: 4, text: "Unreferenced")],
                       "Labels ignore case, and a definition nothing refers to is listed last.")
    }

    func testLeavesUndefinedReferencesAndCodeAlone() {
        let text = "Missing[^nope].\n```\n[^a]: in code\n```\n"
        let (prepared, notes) = Footnotes.preparedForReading(text) { number in "{\(number)}" }
        XCTAssertEqual(prepared, text)
        XCTAssertTrue(notes.isEmpty)
        XCTAssertEqual(Footnotes.preparedForReading("No footnotes here.") { _ in "" }.text, "No footnotes here.")
    }

    func testListsFootnotesWithWhereTheyAreReferenced() {
        let text = "One^[first] two[^b].\n\n[^b]: Second\n[^z]: Orphan\n"
        let listed = Footnotes.listed(in: text)
        XCTAssertEqual(listed.map(\.note.text), ["first", "Second", "Orphan"])
        let source = text as NSString
        XCTAssertEqual(listed.map(\.location), [source.range(of: "^[first]").location, source.range(of: "[^b]").location, source.range(of: "[^z]:").location])
    }

    func testAReferenceBeforeAColonIsAReference() {
        let text = "Two reasons[^why]: speed and size.\n> Quoted[^why]: too.\n\n[^why]: Measured.\n"
        let (prepared, notes) = Footnotes.preparedForReading(text) { number in "{\(number)}" }
        XCTAssertEqual(prepared, "Two reasons{1}: speed and size.\n> Quoted{1}: too.\n\n")
        XCTAssertEqual(notes, [Footnotes.Note(number: 1, text: "Measured.")])
        XCTAssertTrue(Footnotes.parse("> [^quoted]: A definition in a quote is no reference.").references.isEmpty)
    }

    func testAnIndentedDefinitionIsADefinition() {
        let text = "One[^a], two[^b].\n\n  [^a]: Alpha\n   [^b]: Beta\n"
        let (prepared, notes) = Footnotes.preparedForReading(text) { number in "{\(number)}" }
        XCTAssertEqual(prepared, "One{1}, two{2}.\n\n")
        XCTAssertEqual(notes.map(\.text), ["Alpha", "Beta"])
        XCTAssertTrue(Footnotes.parse("    [^a]: Indented code").definitions.isEmpty)
        let line = "  [^a]: Alpha" as NSString
        let spans = MarkdownStyleScanner.spans(in: line, range: NSRange(location: 0, length: line.length))
        XCTAssertEqual(spans.first?.style, .syntaxMarker)
    }

    /// A definition written over several lines without indentation is one paragraph; a blank line or a block ends it.
    func testADefinitionGoesOnOverTheLinesOfItsParagraph() {
        let definitions = Footnotes.parse("[^a]: Alpha goes\non here.\n- a list\n\n[^b]: Beta\n\nText.\n\n[^c]: Gamma\n![[Lab.pdf]]\n").definitions
        XCTAssertEqual(definitions.map(\.text), ["Alpha goes\non here.", "Beta", "Gamma"])
        for block in ["Heading\n===\n", "a | b\n--|--\n"] {
            XCTAssertEqual(Footnotes.parse("[^a]: Alpha\n" + block).definitions.map(\.text), ["Alpha"], block)
        }
    }

    func testAListAndCodeInADefinitionKeepTheirIndentation() {
        let text = "Why[^a].\n\n[^a]: Because:\n\n    - one\n        - two\n"
            + "          ```swift\n          if fast {\n              go()\n          }\n          ```\n\n\tEnd.\n\nText"
        let (prepared, notes) = Footnotes.preparedForReading(text) { number in "{\(number)}" }
        XCTAssertEqual(prepared, "Why{1}.\n\n\nText")
        XCTAssertEqual(notes.map(\.text), ["Because:\n\n- one\n    - two\n      ```swift\n      if fast {\n          go()\n      }\n      ```\n\nEnd."])
    }

    func testAnEmbeddedPartTakesTheDefinitionsItRefersToFromItsNote() {
        let body = "Before[^a].\n\n## Part\nHere[^b] and here[^missing].\n\n## End\n[^a]: Alpha\n[^b]: Beta\n    More.\n"
        let part = "## Part\nHere[^b] and here[^missing].\n"
        let prepared = Footnotes.preparedForReadingKeepingOffsets(embeddedPart: part, of: body) { number in "{\(number)}" }
        XCTAssertEqual(prepared.text.trimmingCharacters(in: .newlines), "## Part\nHere{1} and here[^missing].")
        XCTAssertEqual(prepared.notes, [Footnotes.Note(number: 1, text: "Beta\nMore.")])
        let whereAnd = (prepared.text as NSString).range(of: "and").location
        XCTAssertEqual(prepared.offsets.originalOffset(of: whereAnd), (part as NSString).range(of: "and").location)
    }

    /// The Markdown parser knows no footnotes: one that is a link was the definition of a link named `^1`, and a second
    /// paragraph was code. A renamed note kept its old name there, and the picture was not shared with the note.
    func testLinksAndTagsOfAFootnoteAreRead() throws {
        func links(in text: String) throws -> [String] {
            try NoteLinkScanner.links(in: text).map { link in link.target + " " + (text as NSString).substring(with: link.range) }
        }
        XCTAssertEqual(try links(in: "Text[^1]\n\n[^1]: [Paper](Paper.pdf)\n[^2]: ![](chart.png)\n"),
                       ["Paper.pdf [Paper](Paper.pdf)", "chart.png ![](chart.png)"])
        for (indentation, lineBreak) in [("    ", "\n"), ("\t", "\n"), ("  \t", "\r\n"), ("    ", "\r\n")] {
            let lines = ["Tëxt[^1]", "", "[^1]: First 😀.", "", "See [[Note]] and [é](N.md) #tag", "", "- [item](Item.md)", "", "    code [[A]] `x`", "",
                         "```", "[[B]]", "```"].enumerated().map { index, line in index > 3 && !line.isEmpty ? indentation + line : line }
            let text = (lines + ["", "After [z](Z.md)."]).joined(separator: lineBreak)
            XCTAssertEqual(try links(in: text).filter { link in !link.hasPrefix("A ") },
                           ["Note [[Note]]", "N.md [é](N.md)", "Item.md [item](Item.md)", "Z.md [z](Z.md)"], text)
            XCTAssertEqual(try MarkdownSemantics.parse(text).tags, ["tag"], text)
        }
        let code = "Text[^1]\n\n[^1]: First.\n\n        code [[A]]\n\nText.\n\n    code [[B]]\n"
        XCTAssertEqual(try links(in: code), [])
        XCTAssertEqual(try links(in: "Text[^1]\n\n[^1]: First.\n\n   \tSee [[Note]].\n"), ["Note [[Note]]"], "Three spaces and a tab indent too.")
    }

    /// Graphite looks up the definitions the parser misses right above a table, and took a footnote of one word for one there.
    func testAFootnoteRightAboveATableDefinesNoLink() throws {
        func links(above table: String, _ text: String) throws -> [String] {
            let note = text + "\n" + table
            return try MarkdownSemantics.parse(note).links.map { link in link.target + " " + (note as NSString).substring(with: link.range) }
        }
        let table = "| A | B |\n| - | - |\n| [z](Z.md) | b |\n"
        for footnote in ["[^1]: Paper.pdf", "[^1]: two words", "[^1]: Paper.pdf\n[^2]: Other.pdf"] {
            XCTAssertEqual(try links(above: table, "Text[^1]\n\n" + footnote), ["Z.md [z](Z.md)"], footnote)
        }
        XCTAssertEqual(try links(above: table, "Text[^1]\n\n[^1]: [Paper](Paper.pdf)"), ["Paper.pdf [Paper](Paper.pdf)", "Z.md [z](Z.md)"])
        XCTAssertEqual(try links(above: table, "See[^1] the [paper](Paper.pdf)"), ["Paper.pdf [paper](Paper.pdf)", "Z.md [z](Z.md)"])
        XCTAssertEqual(try links(above: table, "[^1]: Paper.pdf\n\nSee[^1] the [paper](Paper.pdf)"), ["Paper.pdf [paper](Paper.pdf)", "Z.md [z](Z.md)"],
                       "The link's place is not the footnote's.")
        XCTAssertEqual(try links(above: table, "Text [r]\n\n[r]: Paper.pdf"), ["Paper.pdf [r]", "Z.md [z](Z.md)"], "A link's definition still counts.")
    }

    /// A divider right under a footnote is no underline of it: the footnote was a heading then, and the note's title.
    func testADividerUnderAFootnoteMakesItNoHeading() throws {
        for (divider, lineBreak) in [("---", "\n"), ("===", "\n"), ("  -- ", "\r\n"), ("-", "\n")] {
            for footnote in ["[^1]: https://example.org/", "[^1]: Smith, 2020" + lineBreak + "    and [Doe](Doe.md)"] {
                let text = ["Text[^1]", "", footnote, divider, "[z](Z.md)"].joined(separator: lineBreak)
                let semantics = try MarkdownSemantics.parse(text)
                XCTAssertEqual(semantics.headings, [], text)
                XCTAssertEqual(semantics.links.map(\.target), footnote.contains("Doe") ? ["Doe.md", "Z.md"] : ["Z.md"], text)
            }
        }
        XCTAssertEqual(try MarkdownSemantics.parse("[^1]: One.\n\nTitle\n---\n").headings, ["Title"])
    }
}
