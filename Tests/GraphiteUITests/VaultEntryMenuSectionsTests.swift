/**
 * File: VaultEntryMenuSectionsTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The entries of a file's and a folder's menu as values, which the file tree shows with SwiftUI and the library's
 *              grid with UIKit: their order, their groups, and which are left out.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class VaultEntryMenuSectionsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    private func sections(of rawPath: String, isDirectory: Bool, in workspace: WorkspaceModel,
                          surroundings: VaultEntryMenuSurroundings = VaultEntryMenuSurroundings(),
                          requestCreation: @escaping (CreationKind, VaultPath) -> Void = { _, _ in }) throws -> [VaultEntryMenuSection] {
        let entry = VaultEntry(path: try VaultPath(rawPath), isDirectory: isDirectory, size: 5, modified: .now)
        return VaultEntryMenu(entry: entry, workspace: workspace, requestCreation: requestCreation).sections(in: surroundings)
    }

    func testAFilesMenuEndsWithDeleteAndGroupsTheRest() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text.", "Script.pdf": "made up"])
        let sections = try sections(of: "Lecture.md", isDirectory: false, in: workspace)
        XCTAssertEqual(sections.map(\.id), [.opening, .changing, .removing], "No group for conflicts without a conflict.")
        XCTAssertEqual(sections[0].items.first?.id, .entryAction(.openInNewTab))
        XCTAssertFalse(sections[0].items.contains { item in item.id == .openInNewWindow }, "One window only.")
        XCTAssertEqual(Array(sections[1].items.map(\.id).prefix(4)), [.entryAction(.rename), .entryAction(.moveTo), .entryAction(.makeCopy), .share])
        let export = try XCTUnwrap(sections[1].items.first { item in item.id == .exportToPDF })
        XCTAssertFalse(export.isEnabled, "A window that cannot export shows the entry dimmed.")
        XCTAssertEqual(sections[2].items.map(\.id), [.entryAction(.delete)])
        XCTAssertTrue(sections[2].items[0].isDestructive)

        let document = try self.sections(of: "Script.pdf", isDirectory: false, in: workspace)
        XCTAssertFalse(document[1].items.contains { item in item.id == .exportToPDF }, "Export to PDF is a note's.")
        try XCTUnwrap(document[1].items.first { item in item.id == .share }).perform()
        try await waitUntil("a file other than a note goes to the share sheet") { workspace.fileShareRequest != nil }
        XCTAssertEqual(workspace.fileShareRequest?.locations.map(\.lastPathComponent), ["Script.pdf"])
    }

    func testAWindowThatCanOpenOthersOffersOne() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text."])
        let sections = try sections(of: "Lecture.md", isDirectory: false, in: workspace, surroundings: VaultEntryMenuSurroundings(supportsMultipleWindows: true))
        XCTAssertTrue(sections[0].items.contains { item in item.id == .openInNewWindow })
    }

    func testAFoldersMenuMakesItemsInTheFolder() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Course/Lecture.md": "Text."])
        var requests: [String] = []
        let sections = try sections(of: "Course", isDirectory: true, in: workspace) { kind, folder in requests.append("\(kind) in \(folder.rawValue)") }
        XCTAssertEqual(sections.map(\.id), [.opening, .changing, .removing])
        XCTAssertEqual(sections[0].items.first?.title, "New Note")
        XCTAssertEqual(sections[0].items.last?.id, .newFolder)
        sections[0].items[0].perform()
        XCTAssertEqual(requests, ["\(CreationKind.note) in Course"])
        XCTAssertEqual(Set(sections.flatMap(\.items).map(\.id)).count, sections.flatMap(\.items).count, "Each entry once.")
    }

    func testTheBookmarkEntryFollowsTheFileAndThePlugin() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text."])
        func bookmarkEntries() throws -> [VaultEntryMenuItem.Identifier] {
            try sections(of: "Lecture.md", isDirectory: false, in: workspace)[1].items.map(\.id).filter { identifier in
                identifier == .entryAction(.bookmark) || identifier == .entryAction(.removeBookmark)
            }
        }
        XCTAssertEqual(try bookmarkEntries(), [.entryAction(.bookmark)])
        await workspace.toggleBookmark(try VaultPath("Lecture.md"))
        XCTAssertEqual(try bookmarkEntries(), [.entryAction(.removeBookmark)])
    }
}
