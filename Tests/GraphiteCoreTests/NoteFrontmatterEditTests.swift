/**
 * File: NoteFrontmatterEditTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Property changes as one edit of a note's frontmatter: values written in Obsidian's own formats, the text
 *              after the frontmatter untouched, renames kept in place, and Source mode's new property line.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NoteFrontmatterEditTests: XCTestCase {
    private func applying(_ edit: MarkdownTextEdit?, to text: String) -> String {
        guard let edit else { return text }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testPropertiesAreWrittenInObsidiansFormats() throws {
        let note = "Body.\n"
        let properties = [
            NoteProperty(key: "due", value: .date("2027-03-14")),
            NoteProperty(key: "start", value: .dateTime("2027-03-14T09:30")),
            NoteProperty(key: "tags", value: .list(["travel", "lisbon"])),
            NoteProperty(key: "rating", value: .number(4)),
            NoteProperty(key: "done", value: .checkbox(false)),
            NoteProperty(key: "related", value: .text("[[Packing list]]")),
        ]
        let edit = try XCTUnwrap(NoteFrontmatterEdit.replacingProperties(with: properties, in: note, selection: NSRange(location: 0, length: 0)))
        XCTAssertEqual(applying(edit, to: note), """
            ---
            due: 2027-03-14
            start: 2027-03-14T09:30
            tags:
              - travel
              - lisbon
            rating: 4
            done: false
            related: "[[Packing list]]"
            ---
            Body.

            """)
        XCTAssertEqual(edit.range, NSRange(location: 0, length: 0), "only the frontmatter is replaced")
    }

    func testAReplacementTouchesOnlyTheFrontmatterAndMovesTheCursorWithTheText() throws {
        let note = "---\ntitle: Old\n---\nThe body.\n"
        let cursorInBody = NSRange(location: (note as NSString).range(of: "body").location, length: 0)
        let edit = try XCTUnwrap(NoteFrontmatterEdit.replacingProperties(with: [NoteProperty(key: "title", value: .text("A longer title"))],
                                                                         in: note, selection: cursorInBody))
        XCTAssertEqual(edit.range, NSRange(location: 0, length: ("---\ntitle: Old\n---\n" as NSString).length))
        let edited = applying(edit, to: note)
        XCTAssertEqual(edited, "---\ntitle: A longer title\n---\nThe body.\n")
        XCTAssertEqual((edited as NSString).substring(with: NSRange(location: edit.selectionAfter.location, length: 4)), "body")
    }

    func testRemovingTheLastPropertyRemovesTheFrontmatter() {
        let note = "---\n---\nText"
        let edit = NoteFrontmatterEdit.replacingProperties(with: [], in: note, selection: NSRange(location: 9, length: 0))
        XCTAssertEqual(applying(edit, to: note), "Text")
        XCTAssertEqual(edit?.selectionAfter, NSRange(location: 1, length: 0))
    }

    func testUnchangedPropertiesMakeNoEdit() {
        let note = "---\ntitle: Same\n---\n"
        XCTAssertNil(NoteFrontmatterEdit.replacingProperties(with: [NoteProperty(key: "title", value: .text("Same"))], in: note,
                                                             selection: NSRange(location: 0, length: 0)))
    }

    func testACoverIsWrittenAsALinkToItsPicture() throws {
        let note = "---\ntags:\n  - trip\n---\nText"
        let edit = try NoteFrontmatterEdit.settingProperty(NoteBanner.propertyKey, to: .text(NoteBanner.linkText(to: "Attachments/Lisbon cover.jpg")),
                                                           in: note, selection: NSRange(location: 0, length: 0))
        let edited = applying(edit, to: note)
        XCTAssertEqual(edited, "---\ntags:\n  - trip\nbanner: \"[[Attachments/Lisbon cover.jpg]]\"\n---\nText")
        let properties = try XCTUnwrap(NoteProperties.parse("tags:\n  - trip\nbanner: \"[[Attachments/Lisbon cover.jpg]]\"\n"))
        XCTAssertEqual(NoteBanner(properties: properties)?.source, .vaultFile(linkTarget: "Attachments/Lisbon cover.jpg"))
    }

    func testARenameKeepsThePropertysPlaceAndValue() throws {
        let note = "---\nstatus: draft # keep\ndue: 2027-03-14\n---\nBody"
        let edit = try XCTUnwrap(NoteFrontmatterEdit.renamingProperty("status", to: "stage", in: note, selection: NSRange(location: 0, length: 0)))
        XCTAssertEqual(applying(edit, to: note), "---\nstage: draft # keep\ndue: 2027-03-14\n---\nBody")
    }

    func testARenameQuotesANameYAMLWouldReadOtherwise() throws {
        let note = "---\n\"due date\": 2027-03-14\n---\n"
        let edit = try XCTUnwrap(NoteFrontmatterEdit.renamingProperty("due date", to: "true", in: note, selection: NSRange(location: 0, length: 0)))
        XCTAssertEqual(applying(edit, to: note), "---\n\"true\": 2027-03-14\n---\n")
    }

    func testANameWithEscapedQuotesIsRenamedAndMoved() throws {
        let note = "---\n# Books\n\"the \\\"best\\\" one\": 007\n'author''s name': Ann\n---\n"
        let start = NSRange(location: 0, length: 0)
        XCTAssertEqual(applying(try XCTUnwrap(NoteFrontmatterEdit.renamingProperty("author's name", to: "author", in: note, selection: start)), to: note),
                       "---\n# Books\n\"the \\\"best\\\" one\": 007\nauthor: Ann\n---\n")
        XCTAssertEqual(applying(try XCTUnwrap(NoteFrontmatterArrangement.movingProperty("author's name", toPosition: 0, in: note, selection: start)), to: note),
                       "---\n# Books\n'author''s name': Ann\n\"the \\\"best\\\" one\": 007\n---\n")
    }

    func testARenameToAnEmptyOrTakenNameIsRefused() {
        let note = "---\nstatus: draft\nStage: one\n---\n"
        let selection = NSRange(location: 0, length: 0)
        XCTAssertNil(NoteFrontmatterEdit.renamingProperty("status", to: "  ", in: note, selection: selection))
        XCTAssertNil(NoteFrontmatterEdit.renamingProperty("status", to: "stage", in: note, selection: selection), "names are matched without case")
        XCTAssertNil(NoteFrontmatterEdit.renamingProperty("missing", to: "other", in: note, selection: selection))
    }

    func testSourceModesNewPropertyLineGoesBeforeTheClosingLine() {
        let note = "---\ntitle: Trip\n---\nBody"
        let edit = NoteFrontmatterEdit.newPropertyLine(in: note)
        XCTAssertEqual(applying(edit, to: note), "---\ntitle: Trip\n\n---\nBody")
        XCTAssertEqual(edit.selectionAfter, NSRange(location: ("---\ntitle: Trip\n" as NSString).length, length: 0))
    }

    func testSourceModesNewPropertyLineMakesAFrontmatterForANoteWithout() {
        let note = "Body"
        let edit = NoteFrontmatterEdit.newPropertyLine(in: note)
        XCTAssertEqual(applying(edit, to: note), "---\n\n---\nBody")
        XCTAssertEqual(edit.selectionAfter, NSRange(location: 4, length: 0))
        let emptyFrontmatter = "---\n---\n"
        XCTAssertEqual(applying(NoteFrontmatterEdit.newPropertyLine(in: emptyFrontmatter), to: emptyFrontmatter), "---\n\n---\n")
        let windowsNote = "---\r\na: 1\r\n---\r\n"
        XCTAssertEqual(applying(NoteFrontmatterEdit.newPropertyLine(in: windowsNote), to: windowsNote), "---\r\na: 1\r\n\r\n---\r\n")
    }

    func testAnEmptyFrontmatterIsAddedOnlyToANoteWithout() {
        let note = "Text"
        let edit = NoteFrontmatterEdit.emptyFrontmatter(in: note, selection: NSRange(location: 2, length: 0))
        XCTAssertEqual(applying(edit, to: note), "---\n---\nText")
        XCTAssertEqual(edit?.selectionAfter, NSRange(location: 10, length: 0))
        XCTAssertNil(NoteFrontmatterEdit.emptyFrontmatter(in: "---\na: 1\n---\n", selection: NSRange(location: 0, length: 0)))
    }
}
