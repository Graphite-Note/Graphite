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

    /// Opening the PDF, note or file shown in a note goes by its path, which ended at a `#` of a name or a folder (HUNT-804).
    func testALinkToAFileAlreadyFoundLeadsToItWhateverItsNameHolds() throws {
        let source = try VaultPath("Course/x.md")
        for path in ["C# notes/Paper.pdf", "Course/Sheet #2.pdf", "50% off%20.pdf", "Plain.md"] {
            for fragment in [nil, "page=3&rect=72,520,300,540"] {
                let target = WikiLinkResolver.markdownTarget(for: try VaultPath(path), fragment: fragment)
                XCTAssertEqual(WikiLinkResolver.directCandidates(target: target, source: source, isWiki: false).first?.rawValue, path)
                XCTAssertFalse(WikiLinkResolver.isExternalAddress(target, isWiki: false))
                XCTAssertEqual(target.split(separator: "#", maxSplits: 1).dropFirst().first.map(String.init), fragment)
            }
        }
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
