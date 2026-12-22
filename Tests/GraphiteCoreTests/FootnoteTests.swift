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
}
