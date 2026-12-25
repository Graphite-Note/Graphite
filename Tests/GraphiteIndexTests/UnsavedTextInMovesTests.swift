/**
 * File: UnsavedTextInMovesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Whether a move would change a link in text that an open document holds and no save has brought into its file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class UnsavedTextInMovesTests: XCTestCase {
    private func operations(_ files: [String: String]) async throws -> VaultFileOperations {
        let root = try TemporaryVault.make(prefix: "UnsavedTextVault", files: files, for: self).root.resolvingSymlinksInPath()
        let indexFolder = try TemporaryVault.make(prefix: "UnsavedTextIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: root)
        return VaultFileOperations(store: VaultStore(root: root), index: index)
    }

    func testOnlyTextWithALinkTheMoveChangesIsInItsWay() async throws {
        let operations = try await operations(["Course/Lecture.md": "---\naliases: [Talk]\n---\n", "Other.md": "", "Open.md": "Nothing linked."])
        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Course/Lecture.md"), to: try VaultPath("Course/Seminar.md"))
        let open = try VaultPath("Open.md")
        for (text, isChanged) in ["See [[Lecture]].": true, "See [the lecture](Course/Lecture.md).": true, "![[Course/Lecture#Part]]": true,
                                  "See [[Other]], Lecture.": false, "`[[Lecture]]`": false, "": false] {
            let changesLinks = try await operations.plan(plan, changesLinksIn: Data(text.utf8), of: open)
            XCTAssertEqual(changesLinks, isChanged, text)
        }
    }

    /// The file has the link, and the text open does not: the document's next save meets what the move wrote.
    func testAFileThePlanRewritesIsInItsWayWhateverIsTyped() async throws {
        let operations = try await operations(["Lecture.md": "", "Open.md": "See [[Lecture]]."])
        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Lecture.md"), to: try VaultPath("Seminar.md"))
        let changesLinks = try await operations.plan(plan, changesLinksIn: Data(), of: try VaultPath("Open.md"))
        XCTAssertTrue(changesLinks)
    }

    func testACanvasWithACardOfTheMovedFileIsInItsWay() async throws {
        let operations = try await operations(["Lecture.md": "", "Board.canvas": #"{"nodes":[],"edges":[]}"#])
        let plan = try await operations.linkUpdates(forMoving: try VaultPath("Lecture.md"), to: try VaultPath("Seminar.md"))
        let board = try VaultPath("Board.canvas")
        func canvas(of file: String) -> Data {
            Data(#"{"nodes":[{"id":"1000000000000001","type":"file","file":"\#(file)","x":0,"y":0,"width":400,"height":400}],"edges":[]}"#.utf8)
        }
        let isWithCardInTheWay = try await operations.plan(plan, changesLinksIn: canvas(of: "Lecture.md"), of: board)
        let isWithOtherCardInTheWay = try await operations.plan(plan, changesLinksIn: canvas(of: "Other.md"), of: board)
        XCTAssertTrue(isWithCardInTheWay)
        XCTAssertFalse(isWithOtherCardInTheWay)
    }
}
