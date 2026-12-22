import XCTest
@testable import GraphiteCore

/// Where links lead, as Obsidian resolves them.
final class WikiLinkResolverTests: XCTestCase {
    /// `[[/Folder/Note]]` starts at the vault root, and only there: it named a path beside the note.
    func testALinkStartingWithASlashIsFromTheVaultRootOnly() throws {
        let source = try VaultPath("A/x.md")
        XCTAssertEqual(WikiLinkResolver.directCandidates(target: "/Folder/Note", source: source).map(\.rawValue), ["Folder/Note.md", "Folder/Note"])
    }

    /// A Wikilink is written as the file is named; a Markdown link is percent-encoded.
    func testOnlyMarkdownLinksArePercentDecoded() throws {
        let source = try VaultPath("x.md")
        XCTAssertEqual(WikiLinkResolver.directCandidates(target: "A%20B", source: source, isWiki: true).first?.rawValue, "A%20B.md")
        XCTAssertEqual(WikiLinkResolver.directCandidates(target: "A%20B.md", source: source, isWiki: false).first?.rawValue, "A B.md")
    }

    /// The quick ways past Foundation for plain names give what Foundation gives.
    func testCandidatesInOrderWithoutRepeats() throws {
        let source = try VaultPath("A/x.md")
        func candidates(_ target: String, from source: VaultPath, isWiki: Bool = true) -> [String] {
            WikiLinkResolver.directCandidates(target: target, source: source, isWiki: isWiki).map(\.rawValue)
        }
        XCTAssertEqual(candidates("Note", from: source), ["Note.md", "A/Note.md", "Note", "A/Note"])
        XCTAssertEqual(candidates("Note", from: try VaultPath("x.md")), ["Note.md", "Note"], "At the root both places are one.")
        XCTAssertEqual(candidates("Plan.pdf#page=2", from: source), ["Plan.pdf", "A/Plan.pdf", "Plan.pdf.md", "A/Plan.pdf.md"])
        XCTAssertEqual(candidates("../Note", from: source), ["Note.md", "Note"])
        XCTAssertEqual(candidates("#Heading", from: source), ["A/x.md"])
        XCTAssertEqual(candidates("https://example.org/a", from: source), [])
        XCTAssertEqual(candidates("mailto:a@b.c", from: source, isWiki: false), [])
        XCTAssertEqual(WikiLinkResolver.comparisonKey("e\u{301}").unicodeScalars.count, 1)
        XCTAssertEqual(WikiLinkResolver.comparisonKey("plain"), "plain")
    }
}
