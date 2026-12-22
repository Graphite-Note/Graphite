/**
 * File: VaultURITests.swift
 * -------------------------
 * Layer: Tests
 * Description: The graphite:// and obsidian:// links Graphite reads and writes.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 16/11/2026
 */

import XCTest
@testable import GraphiteCore

final class VaultURITests: XCTestCase {
    private func uri(_ text: String) -> VaultURI? {
        URL(string: text).flatMap(VaultURI.init(url:))
    }

    func testReadsObsidiansActions() {
        XCTAssertEqual(uri("graphite://open?vault=Physics&file=Course%2FLecture%201"), VaultURI(vault: "Physics", action: .open(file: "Course/Lecture 1", path: nil)))
        XCTAssertEqual(uri("obsidian://open?vault=Physics&file=Lecture%201%23Aliasing"), VaultURI(vault: "Physics", action: .open(file: "Lecture 1#Aliasing", path: nil)),
                       "A link copied from Obsidian works as it is.")
        XCTAssertEqual(uri("graphite://open?vault=Physics"), VaultURI(vault: "Physics", action: .open(file: nil, path: nil)))
        XCTAssertEqual(uri("graphite://open?path=%2FUsers%2Fme%2FPhysics%2FLecture.md"), VaultURI(vault: nil, action: .open(file: nil, path: "/Users/me/Physics/Lecture.md")))
        XCTAssertEqual(uri("graphite://search?vault=Physics&query=tag%3A%23exam"), VaultURI(vault: "Physics", action: .search(query: "tag:#exam")))
        XCTAssertEqual(uri("graphite://daily?vault=Physics"), VaultURI(vault: "Physics", action: .daily))
        XCTAssertEqual(uri("graphite://read?vault=Physics&file=Course%2FLecture%201"), VaultURI(vault: "Physics", action: .read(file: "Course/Lecture 1")),
                       "Graphite's own action: open the note and read it aloud.")
        XCTAssertNil(uri("graphite://read?vault=Physics"), "Reading needs a note.")
        XCTAssertEqual(uri("GRAPHITE://OPEN?Vault=Physics&FILE=Note"), VaultURI(vault: "Physics", action: .open(file: "Note", path: nil)), "Ignoring capitals.")
        XCTAssertEqual(uri("obsidian:open?vault=Physics&file=Note"), VaultURI(vault: "Physics", action: .open(file: "Note", path: nil)))
        XCTAssertEqual(uri("obsidian://vault/Physics/Course/Lecture%201"), VaultURI(vault: "Physics", action: .open(file: "Course/Lecture 1", path: nil)))
    }

    func testReadsAndWritesTheGuideLink() {
        XCTAssertEqual(uri("graphite://guide"), VaultURI(vault: nil, action: .guide(file: nil, freshCopy: false)))
        XCTAssertEqual(uri("graphite://guide?file=1%20New%20to%20files%2FWhat%20a%20vault%20is"),
                       VaultURI(vault: nil, action: .guide(file: "1 New to files/What a vault is", freshCopy: false)))
        XCTAssertEqual(uri("graphite://guide?fresh=true&vault=Physics"), VaultURI(vault: nil, action: .guide(file: nil, freshCopy: true)),
                       "The guide is always its own vault, whatever a link names.")
        for (file, freshCopy) in [(nil, false), ("Start here", false), ("4 Making notes look good/Math", true), ("Café #2", false)] as [(String?, Bool)] {
            let link = try? XCTUnwrap(VaultURI.guideLink(to: file, freshCopy: freshCopy))
            XCTAssertEqual(link.flatMap(VaultURI.init(url:)), VaultURI(vault: nil, action: .guide(file: file, freshCopy: freshCopy)), "\(String(describing: file))")
        }
    }

    func testReadsNewNotes() {
        XCTAssertEqual(uri("graphite://new?vault=Inbox&name=Idea&content=Buy%20milk%0Aand%20bread"),
                       VaultURI(vault: "Inbox", action: .new(name: "Idea", file: nil, path: nil, content: "Buy milk\nand bread", opensNote: true, mode: .unique)))
        XCTAssertEqual(uri("graphite://new?file=Inbox%2FIdea&content=More&append"),
                       VaultURI(vault: nil, action: .new(name: nil, file: "Inbox/Idea", path: nil, content: "More", opensNote: true, mode: .append)), "A flag without a value is on.")
        XCTAssertEqual(uri("graphite://new?name=Idea&overwrite=true&append=true&silent=true"),
                       VaultURI(vault: nil, action: .new(name: "Idea", file: nil, path: nil, content: "", opensNote: false, mode: .append)),
                       "As in Obsidian, overwriting needs the note's text not to be kept.")
        XCTAssertEqual(uri("obsidian://new?name=Idea&content=More&prepend&overwrite"),
                       VaultURI(vault: nil, action: .new(name: "Idea", file: nil, path: nil, content: "More", opensNote: true, mode: .prepend)))
        // HUNT-199: Obsidian's `path` names the note by its full file system path; it used to be ignored.
        XCTAssertEqual(uri("obsidian://new?vault=Physics&path=%2FUsers%2Fme%2FPhysics%2FNotes%2FIdea&content=hello"),
                       VaultURI(vault: "Physics", action: .new(name: nil, file: nil, path: "/Users/me/Physics/Notes/Idea", content: "hello", opensNote: true, mode: .unique)))
        XCTAssertEqual(uri("graphite://new?name=Idea&silent=false"),
                       VaultURI(vault: nil, action: .new(name: "Idea", file: nil, path: nil, content: "", opensNote: true, mode: .unique)))
    }

    func testPrependsBelowThePropertiesWithAnEmptyLineAfter() {
        XCTAssertEqual(VaultURI.prepending("new", to: "old\ntext"), "new\n\nold\ntext")
        XCTAssertEqual(VaultURI.prepending("new\n", to: "\nold"), "new\n\nold")
        XCTAssertEqual(VaultURI.prepending("new", to: "---\nstatus: todo\n---\nold"), "---\nstatus: todo\n---\nnew\n\nold")
        XCTAssertEqual(VaultURI.prepending("new", to: "---\nstatus: todo\n---"), "---\nstatus: todo\n---\nnew")
        XCTAssertEqual(VaultURI.prepending("new", to: "---\r\na: 1\r\n---\r\nold"), "---\r\na: 1\r\n---\r\nnew\r\n\r\nold", "Windows line endings.")
        XCTAssertEqual(VaultURI.prepending("new", to: ""), "new")
        XCTAssertEqual(VaultURI.prepending("", to: "old"), "old")
    }

    func testAppendsOnALineOfItsOwn() {
        XCTAssertEqual(VaultURI.appending("new", to: "old"), "old\nnew")
        XCTAssertEqual(VaultURI.appending("new", to: "old\n"), "old\nnew")
        XCTAssertEqual(VaultURI.appending("new", to: ""), "new")
        XCTAssertEqual(VaultURI.appending("", to: "old"), "old")
    }

    func testAppendingPreservesTheNotesLineEndings() {
        XCTAssertEqual(VaultURI.appending("new", to: "first\r\nsecond"), "first\r\nsecond\r\nnew")
        XCTAssertEqual(VaultURI.appending("new", to: "first\rsecond"), "first\rsecond\rnew")
        XCTAssertEqual(VaultURI.appending("new", to: "old\r"), "old\rnew")
        XCTAssertEqual(VaultURI.appending("new", to: "old\r\n"), "old\r\nnew")
    }

    func testRefusesOtherLinks() {
        XCTAssertNil(uri("https://obsidian.md/open?vault=Physics"))
        XCTAssertNil(uri("graphite://?file=Note"), "No action.")
        // Other actions are plugins', with their parameters as written.
        XCTAssertEqual(uri("graphite://delete?file=Note"), VaultURI(vault: nil, action: .plugin(action: "delete", parameters: ["file": "Note"])))
        XCTAssertEqual(uri("obsidian://advanced-uri?vault=Sweep&filepath=Plugin%20sweep%2FEditing.md&data=Hello&mode=append"),
                       VaultURI(vault: "Sweep", action: .plugin(action: "advanced-uri", parameters: ["vault": "Sweep", "filepath": "Plugin sweep/Editing.md", "data": "Hello", "mode": "append"])))
        XCTAssertEqual(uri("obsidian://smart-plugins/callback?code=1"), VaultURI(vault: nil, action: .plugin(action: "smart-plugins/callback", parameters: ["code": "1"])))
        XCTAssertNil(uri("graphite://vault"))
    }

    func testWritesLinksAsObsidianDoes() throws {
        XCTAssertEqual(VaultURI.openingLink(to: try VaultPath("Course/Lecture 1.md"), inVaultNamed: "My Physics"),
                       "graphite://open?vault=My%20Physics&file=Course/Lecture%201")
        XCTAssertEqual(VaultURI.openingLink(to: try VaultPath("Media/Figure #2.png"), inVaultNamed: "V"), "graphite://open?vault=V&file=Media/Figure%20%232.png")
        let link = VaultURI.openingLink(to: try VaultPath("Études/Zoë & co?.md"), inVaultNamed: "Café")
        XCTAssertEqual(uri(link), VaultURI(vault: "Café", action: .open(file: "Études/Zoë & co?", path: nil)), "What is written reads back.")
    }
}
