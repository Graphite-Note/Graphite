import GraphiteTestSupport
import XCTest
@testable import GraphiteCore

final class BlockEmbedTests: XCTestCase {
    func testEmbedsShowTheBlockOrSection() {
        let body = "# One\nintro\n\n## Two\nPara ^abc\n\nother"
        XCTAssertEqual(NoteBlocks.embeddedPart(of: body, subpath: "^abc"), "Para")
        XCTAssertEqual(NoteBlocks.embeddedPart(of: body, subpath: "Two"), "## Two\nPara ^abc\n\nother")
        // A subpath that names nothing is reported, as in Obsidian, not shown as the whole note.
        XCTAssertNil(NoteBlocks.embeddedPart(of: body, subpath: "^missing"))
        XCTAssertNil(NoteBlocks.embeddedPart(of: body, subpath: "Missing heading"))
        XCTAssertEqual(NoteBlocks.embeddedPart(of: body, subpath: nil), body)
    }

    /// Obsidian writes such embeds when wikilinks are off, and Graphite for a base's view.
    func testThePartAMarkdownEmbedNamesIsReadDecodedAndAWikilinksAsWritten() throws {
        func embed(_ source: String) throws -> EmbedReference { try XCTUnwrap(EmbedLocator.embed(at: 3, in: source as NSString), source) }
        XCTAssertEqual(try embed("![law](Lecture.md#Second%20law)").subpath, "Second law")
        XCTAssertEqual(try embed("![law](Lecture.md#%5Eabc)").subpath, "^abc")
        XCTAssertEqual(try embed("![](Courses.base#Open%20%7C%20Late)").subpath, "Open | Late")
        XCTAssertEqual(try embed("![](Lecture.md#50%)").subpath, "50%", "What is no encoding stays as written.")
        XCTAssertEqual(try embed("![[Lecture#Rates of 5%20]]").subpath, "Rates of 5%20", "A wikilink is written as it is.")
        XCTAssertEqual(try embed("![](Lecture.pdf#search=a%26b)").writtenSubpath, "search=a%26b", "The values of a PDF's place are decoded one by one.")
        XCTAssertNil(try embed("![](Lecture.md)").subpath)
    }
}
