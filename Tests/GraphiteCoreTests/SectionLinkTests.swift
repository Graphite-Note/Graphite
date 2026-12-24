/**
 * File: SectionLinkTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: Links to a note's sections kept on PDF pages: the section a drag starts in, the obsidian:// address
 *              written for other PDF readers, and that address read back.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
@testable import GraphiteCore

final class SectionLinkTests: XCTestCase {
    private let note = """
    ---
    tags: [physics]
    # not a heading: YAML
    ---
    # Entropy

    Entropy counts the states. ^counting

    A paragraph with no identifier.

    ## Second law

    - It never decreases.
    """

    private func location(of fragment: String) -> Int {
        (note as NSString).range(of: fragment).location
    }

    private var notePath: VaultPath { get throws { try VaultPath("Physics/Lecture 1.md") } }

    func testADragOnAHeadingLinksItsSection() throws {
        let result = SectionLink.link(startingAt: location(of: "Second law") + 3, in: note, notePath: try notePath)
        XCTAssertEqual(result.link, SectionLink(note: "Physics/Lecture 1", subpath: "Second law"))
        XCTAssertNil(result.identifierEdit)
        XCTAssertEqual(result.link.linkText, "Physics/Lecture 1#Second law")
        XCTAssertEqual(result.link.title, "Lecture 1 › Second law")
    }

    func testADragInABlockWithAnIdentifierLinksTheBlock() throws {
        let result = SectionLink.link(startingAt: location(of: "counts the states"), in: note, notePath: try notePath)
        XCTAssertEqual(result.link.subpath, "^counting")
        XCTAssertNil(result.identifierEdit)
        XCTAssertEqual(result.link.title, "Lecture 1", "A block is named by its note, as Obsidian names it.")
    }

    func testADragInABlockWithoutAnIdentifierGivesItOne() throws {
        let result = SectionLink.link(startingAt: location(of: "no identifier"), in: note, notePath: try notePath)
        let subpath = try XCTUnwrap(result.link.subpath)
        XCTAssertTrue(subpath.hasPrefix("^"))
        let edit = try XCTUnwrap(result.identifierEdit)
        let edited = (note as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertTrue(edited.contains("A paragraph with no identifier. " + subpath), edited)
        XCTAssertEqual(NoteBlocks.embeddedPart(of: edited, subpath: subpath), "A paragraph with no identifier.")
    }

    func testADragOnABlankLineLinksTheSectionAboveAndFrontmatterLinksTheNote() throws {
        let blankLineAfterSecondLaw = location(of: "## Second law") + "## Second law\n".utf16.count
        XCTAssertEqual(SectionLink.link(startingAt: blankLineAfterSecondLaw, in: note, notePath: try notePath).link.subpath, "Second law")
        XCTAssertNil(SectionLink.link(startingAt: location(of: "not a heading"), in: note, notePath: try notePath).link.subpath,
                     "A YAML comment in the frontmatter is not a heading, and the frontmatter links the whole note.")
    }

    func testAnAddressFollowsItsNoteToItsNewPlaceAndKeepsItsVaultAndHeading() throws {
        let address = "obsidian://open?vault=Study&file=Physics%2FLecture%201%23Entropy"
        let moves = [try VaultPath("Physics/Lecture 1.md"): try VaultPath("Archive/Thermodynamics.md")]
        XCTAssertEqual(SectionLink.address(address, following: moves), "obsidian://open?vault=Study&file=Archive%2FThermodynamics%23Entropy")
        XCTAssertNil(SectionLink.address(address, following: [try VaultPath("Physics/Lecture 2.md"): try VaultPath("Lecture 2.md")]),
                     "A move of another note leaves it as it is.")
        XCTAssertNil(SectionLink.address("https://example.com", following: moves))
    }

    /// HUNT-904: The address of `C#/Topic` read as the heading `/Topic#Pointers` of a note `C`.
    func testTheAddressOfANoteInAFolderWithANumberSignReadsBack() throws {
        for link in [SectionLink(note: "C#/Topic", subpath: "Pointers"), SectionLink(note: "C#/Topic", subpath: nil),
                     SectionLink(note: "C# notes", subpath: "^block"), SectionLink(note: "C#/50% done", subpath: "Part #2")] {
            let url = try XCTUnwrap(link.openingURL(inVaultNamed: "Study"))
            XCTAssertEqual(SectionLink(openingURL: url), link)
            XCTAssertEqual(VaultURI(url: url)?.action, .open(file: link.linkText, path: nil), "Obsidian and earlier versions read the address as before.")
            let links = try MarkdownSemantics.parse(link.writtenLink).links
            XCTAssertEqual(links.map(LinkRewriter.writtenPath), [link.note], "The index records the note, not C: \(link.writtenLink)")
            XCTAssertEqual(link.target.isWiki, false)
        }
        XCTAssertEqual(SectionLink(note: "C#/Topic", subpath: "Pointers").target.text, "C%23/Topic#Pointers")
        XCTAssertEqual(SectionLink(note: "Topic", subpath: "Pointers").writtenLink, "[[Topic#Pointers]]")

        let addressWrittenBefore = try XCTUnwrap(URL(string: "obsidian://open?vault=Study&file=C%23%2FTopic%23Pointers"))
        XCTAssertEqual(SectionLink(openingURL: addressWrittenBefore), SectionLink(note: "C", subpath: "/Topic#Pointers"), "Read as before.")
        let moves = [try VaultPath("C#/Topic.md"): try VaultPath("Languages/Topic.md")]
        let address = try XCTUnwrap(SectionLink(note: "C#/Topic", subpath: "Pointers").openingURL(inVaultNamed: "Study")).absoluteString
        XCTAssertEqual(SectionLink.address(address, following: moves), "obsidian://open?vault=Study&file=Languages%2FTopic%23Pointers")
    }

    /// The other notes an earlier version's address may name, the longest first; none where the note is certain.
    func testAnAddressWithoutItsNoteNamesTheOtherNotesItMayMean() throws {
        let addressWrittenBefore = try XCTUnwrap(URL(string: "obsidian://open?vault=Study&file=C%23%2FTopic%23Part%20%232"))
        let link = try XCTUnwrap(SectionLink(openingURL: addressWrittenBefore))
        XCTAssertEqual(link.otherReadings, [SectionLink(note: "C#/Topic#Part #2", subpath: nil), SectionLink(note: "C#/Topic#Part ", subpath: "2"),
                                            SectionLink(note: "C#/Topic", subpath: "Part #2")])
        XCTAssertEqual(link.otherReadings.map { reading in reading.wholeNotePath?.rawValue }, ["C#/Topic#Part #2.md", "C#/Topic#Part .md", "C#/Topic.md"])
        XCTAssertEqual(SectionLink(note: "C#/Topic", subpath: "Pointers").otherReadings, [], "The note was named once more.")
        XCTAssertEqual(SectionLink(note: "Topic", subpath: nil).otherReadings, [])
        XCTAssertEqual(SectionLink(note: "Topic", subpath: String(repeating: "#", count: 10_000)).otherReadings.count, 16, "A made-up address asks for few files.")
    }

    /// `Lecture 1.pdf` names the PDF, so the addresses of the note `Lecture 1.pdf.md` keep its `.md`.
    func testTheAddressOfANoteNamedAsAnotherFileNamesTheNote() throws {
        let notesOnPDF = try VaultPath("Physics/Lecture 1.pdf.md")
        let link = SectionLink(notePath: notesOnPDF, subpath: "Entropy")
        let url = try XCTUnwrap(link.openingURL(inVaultNamed: "Study"))

        XCTAssertEqual(link.note, "Physics/Lecture 1.pdf.md")
        XCTAssertEqual(SectionLink(openingURL: url), link)
        XCTAssertEqual(SectionLink.address(url.absoluteString, following: [notesOnPDF: try VaultPath("Entropy.md")]), "obsidian://open?vault=Study&file=Entropy%23Entropy")
        XCTAssertEqual(VaultURI.openingLink(to: notesOnPDF, inVaultNamed: "Study"), "graphite://open?vault=Study&file=Physics/Lecture%201.pdf.md")
        XCTAssertEqual(SectionLink(notePath: try VaultPath("Version 1.2.md"), subpath: nil).note, "Version 1.2")
    }

    func testTheAddressIsObsidiansAndReadsBack() throws {
        let link = SectionLink(note: "Physics/Lecture 1", subpath: "Second law & more")
        let url = try XCTUnwrap(link.openingURL(inVaultNamed: "Study Vault"))
        XCTAssertEqual(url.absoluteString, "obsidian://open?vault=Study%20Vault&file=Physics%2FLecture%201%23Second%20law%20%26%20more")
        XCTAssertEqual(SectionLink(openingURL: url), link)
        XCTAssertEqual(SectionLink.vaultName(ofOpeningURL: url), "Study Vault")
        let graphiteAddress = try XCTUnwrap(URL(string: "graphite://open?vault=V&file=Note.md"))
        XCTAssertEqual(SectionLink(openingURL: graphiteAddress), SectionLink(note: "Note", subpath: nil))
        XCTAssertNil(SectionLink(openingURL: try XCTUnwrap(URL(string: "https://example.com/Note"))))
    }
}
