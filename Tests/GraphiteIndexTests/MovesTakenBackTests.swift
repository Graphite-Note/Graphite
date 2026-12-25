/**
 * File: MovesTakenBackTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: A move taken back gives the notes it rewrote their links as they were written, and no move changes a link
 *              that goes on meaning its file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class MovesTakenBackTests: XCTestCase {
    private func operations(_ files: [String: String]) async throws -> VaultFileOperations {
        let root = try TemporaryVault.make(prefix: "TakenBackVault", files: files, for: self).root.resolvingSymlinksInPath()
        let indexFolder = try TemporaryVault.make(prefix: "TakenBackIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: root)
        return VaultFileOperations(store: VaultStore(root: root), index: index)
    }

    private func move(_ path: String, to destination: String, with operations: VaultFileOperations,
                      givingBack textsBeforeMove: [VaultPath: NoteTextBeforeMove]? = nil) async throws -> MoveReport {
        let path = try VaultPath(path), destination = try VaultPath(destination)
        let plan = try await operations.linkUpdates(forMoving: path, to: destination, givingBack: textsBeforeMove)
        let report = try await operations.move(path, to: destination, applying: plan)
        _ = try await operations.index.reconcile(root: operations.store.root)
        return report
    }

    private func text(_ path: String, of operations: VaultFileOperations) throws -> String {
        String(decoding: try Data(contentsOf: operations.store.root.appendingPathComponent(path)), as: UTF8.self)
    }

    private static let sharedNames = [
        "Archive/readme.md": "", "Notes/README.md": "See [[../Home]] and [[readme]].",
        "Home.md": "\u{FEFF}---\r\nrelated: \"[[readme]]\"\r\n---\r\n[[README#Part|there]] [x](Notes/README.md) [[/Notes/README]] ![[Notes/readme]]\r\n",
        "Board.canvas": #"{"nodes":[{"id":"1","type":"file","file":"Notes\/README.md","x":0,"y":0,"width":4,"height":4},"#
            + #"{"id":"2","type":"text","text":"[[README]]","x":0,"y":9,"width":4,"height":4}],"edges":[]}"#,
    ]

    func testAMoveTakenBackLeavesEveryFileAsItWas() async throws {
        let operations = try await operations(Self.sharedNames)
        for (path, destination) in [("Notes/README.md", "Old/Kept.md"), ("Notes", "Other"), ("Home.md", "Notes/Start.md")] {
            let report = try await move(path, to: destination, with: operations)
            XCTAssertFalse(report.updatedNotes.isEmpty, path)
            _ = try await move(destination, to: path, with: operations, givingBack: report.textsBeforeMove)
            for (file, contents) in Self.sharedNames { XCTAssertEqual(try text(file, of: operations), contents, "\(file) after \(path)") }
        }
    }

    /// At the top level the whole path is the name itself, so the move there changes no link.
    func testALinkLeftAloneByTheMoveIsLeftAloneWhenItIsTakenBack() async throws {
        let files = ["Archive/Plan.md": "", "Notes/Plan.md": "", "Notes/Home.md": "[[Plan]] [x](Plan.md)"]
        let operations = try await operations(files)
        let report = try await move("Notes/Plan.md", to: "Plan.md", with: operations)
        _ = try await move("Plan.md", to: "Notes/Plan.md", with: operations, givingBack: report.textsBeforeMove)
        XCTAssertEqual(try text("Notes/Home.md", of: operations), "[[Plan]] [x](Plan.md)")
    }

    /// Beside the note for a while, the file would be linked by its relative path from then on.
    func testAMarkdownLinkByAFilesNameStaysOneWhenTheFileWasBesideTheNote() async throws {
        let operations = try await operations(["Archive/Plan.md": "", "Notes/Home.md": "[x](Plan.md)"])
        let report = try await move("Archive/Plan.md", to: "Notes/Plan.md", with: operations)
        _ = try await move("Notes/Plan.md", to: "Archive/Plan.md", with: operations, givingBack: report.textsBeforeMove)
        XCTAssertEqual(try text("Notes/Home.md", of: operations), "[x](Plan.md)")
    }

    /// What was typed since stays, and the links still follow.
    func testANoteChangedSinceTheMoveKeepsItsNewText() async throws {
        let operations = try await operations(["Archive/Plan.md": "", "Notes/Plan.md": "", "Notes/Home.md": "[[Plan]]"])
        let report = try await move("Notes/Plan.md", to: "Notes/Idea.md", with: operations)
        XCTAssertEqual(try text("Notes/Home.md", of: operations), "[[Idea]]")
        try Data("[[Idea]] and more".utf8).write(to: operations.store.root.appendingPathComponent("Notes/Home.md"))
        _ = try await operations.index.reconcile(root: operations.store.root)
        _ = try await move("Notes/Idea.md", to: "Notes/Plan.md", with: operations, givingBack: report.textsBeforeMove)
        XCTAssertEqual(try text("Notes/Home.md", of: operations), "[[Notes/Plan]] and more")
    }

    /// The name alone would now mean the note made since, the closer of the two.
    func testALinkIsNotGivenBackWhenAnotherFileTookItsName() async throws {
        let operations = try await operations(["Archive/Plan.md": "", "Notes/Home.md": "[[Plan]]"])
        let report = try await move("Archive/Plan.md", to: "Archive/Idea.md", with: operations)
        try Data().write(to: operations.store.root.appendingPathComponent("Notes/Plan.md"))
        _ = try await operations.index.reconcile(root: operations.store.root)
        _ = try await move("Archive/Idea.md", to: "Archive/Plan.md", with: operations, givingBack: report.textsBeforeMove)
        XCTAssertEqual(try text("Notes/Home.md", of: operations), "[[Archive/Plan]]")
    }

    func testANoteRenamedInItsFolderKeepsItsLinksToOtherFiles() async throws {
        let note = "[[readme]] [[Slides.pdf]] [x](../Archive/readme.md)"
        let operations = try await operations(["Archive/readme.md": "", "Notes/README.md": "", "One/Slides.pdf": "", "Two/Slides.pdf": "", "Notes/Daily.md": note])
        let report = try await move("Notes/Daily.md", to: "Notes/Journal.md", with: operations)
        XCTAssertEqual(report.updatedNotes, [])
        XCTAssertEqual(try text("Notes/Journal.md", of: operations), note)
    }

    /// Obsidian finds no note by its alias, so a rename writes the new name; taking it back leaves the alias that was there.
    func testALinkByAnAliasTheNoteWasCalledAsMeanwhileIsLeftAlone() async throws {
        let operations = try await operations(["Mechanics.md": "---\naliases: [Talk]\n---\n", "Home.md": "[[Talk]] [[talk|shown]] [x](Mechanics.md)"])
        let report = try await move("Mechanics.md", to: "Talk.md", with: operations)
        _ = try await move("Talk.md", to: "Mechanics.md", with: operations, givingBack: report.textsBeforeMove)
        XCTAssertEqual(try text("Home.md", of: operations), "[[Talk]] [[talk|shown]] [x](Mechanics.md)")
        _ = try await move("Mechanics.md", to: "Talk.md", with: operations)
        _ = try await move("Talk.md", to: "Lecture.md", with: operations)
        XCTAssertEqual(try text("Home.md", of: operations), "[[Lecture]] [[Lecture|shown]] [x](Lecture.md)")
    }
}
