/**
 * File: NoteExclusionsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Which notes a folder, a file, a tag or a property keeps out of the system's index.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class NoteExclusionsTests: XCTestCase {
    func testAFolderKeepsOutEverythingInItAndNothingBesideIt() throws {
        let exclusions = NoteExclusions(folders: [try VaultPath("Private/Journal")], files: [try VaultPath("Team/Salaries.md")])
        for path in ["Private/Journal/a.md", "Private/Journal/2026/b.md", "private/journal/c.md", "Team/Salaries.md", "team/salaries.md"] {
            XCTAssertTrue(exclusions.excludesFile(at: try VaultPath(path)), path)
        }
        for path in ["Private/Journal.md", "Private/Journals/a.md", "Private/a.md", "Team/Salaries 2.md"] {
            XCTAssertFalse(exclusions.excludesFile(at: try VaultPath(path)), path)
        }
        XCTAssertTrue(NoteExclusions(folders: [.root]).excludesFile(at: try VaultPath("a.md")))
        XCTAssertFalse(NoteExclusions().excludesFile(at: try VaultPath("a.md")))
        XCTAssertFalse(exclusions.dependOnContents)
    }

    func testTagsAndPropertiesKeepNotesOutByTheirText() throws {
        let path = try VaultPath("a.md")
        let byTag = NoteExclusions(tags: ["private"])
        XCTAssertTrue(byTag.dependOnContents)
        for text in ["Text #Private", "#private/health", "---\ntags: [private]\n---\n", "---\ntags: work, private\n---\n"] {
            XCTAssertTrue(byTag.excludesNote(at: path, markdown: text), text)
        }
        for text in ["#privateer", "private", "`#private`", ""] { XCTAssertFalse(byTag.excludesNote(at: path, markdown: text), text) }

        let byProperty = NoteExclusions(properties: [.init(name: "Status", value: "draft"), .init(name: "secret")])
        for text in ["---\nstatus: Draft\n---\n", "---\nstatus: [ok, draft]\n---\n", "---\nSecret:\n---\n", "---\nsecret: false\n---\n"] {
            XCTAssertTrue(byProperty.excludesNote(at: path, markdown: text), text)
        }
        for text in ["---\nstatus: done\n---\nsecret: true", "draft"] { XCTAssertFalse(byProperty.excludesNote(at: path, markdown: text), text) }
    }

    func testANoteWhosePropertiesCannotBeReadStaysOutWhenTheyDecide() throws {
        let path = try VaultPath("a.md"), broken = "---\nsecret: [open\n---\nText"
        XCTAssertTrue(NoteExclusions(properties: [.init(name: "secret")]).excludesNote(at: path, markdown: broken))
        XCTAssertFalse(NoteExclusions(files: [try VaultPath("b.md")]).excludesNote(at: path, markdown: broken))
    }

    func testExclusionsAreStoredAndReadBack() throws {
        let exclusions = NoteExclusions(folders: [try VaultPath("A")], files: [try VaultPath("b.md")], tags: ["c"], properties: [.init(name: "d"), .init(name: "e", value: "f")])
        XCTAssertEqual(try JSONDecoder().decode(NoteExclusions.self, from: JSONEncoder().encode(exclusions)), exclusions)
    }
}
