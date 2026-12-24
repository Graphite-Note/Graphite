/**
 * File: SeparateCopyIndexTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The copy a note or canvas in conflict saves its edits to is known to the index (search, links,
 *              Quick Switcher) at once. macOS's report of the new file is left out as Graphite's own write.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class SeparateCopyIndexTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    /// Whether a link to `path` leads there, by the window's index.
    private func isLinkable(_ path: VaultPath, in workspace: WorkspaceModel) async throws -> Bool {
        try await XCTUnwrap(workspace.index).resolve(path.rawValue, from: path, isWiki: true) == [path]
    }

    func testTheCopyOfANoteInConflictIsInTheIndex() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "First.\n"])
        try await waitUntil { workspace.hasCompletedIndexScan }
        try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text += "Marigold.\n"
        try Data("Written elsewhere.\n".utf8).write(to: vault.appendingPathComponent("Lecture.md"))

        let copy = try await note.saveSeparateCopy()

        try await waitUntil { try await self.isLinkable(copy, in: workspace) }
    }

    func testTheCopyOfACanvasInConflictIsInTheIndex() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Board.canvas": #"{"nodes":[],"edges":[]}"#])
        try await waitUntil { workspace.hasCompletedIndexScan }
        try await testBed.open("Board.canvas", in: workspace)
        let canvas = try XCTUnwrap(workspace.canvasSession)
        let card = CanvasNode(id: "1", content: .text("Marigold"), frame: CGRect(x: 0, y: 0, width: 200, height: 60))
        canvas.perform([.add(nodes: [card], edges: [])], named: "Add")
        try Data(#"{"nodes":[],"edges":[], "metadata":{}}"#.utf8).write(to: vault.appendingPathComponent("Board.canvas"))

        let copy = try await canvas.saveSeparateCopy()

        try await waitUntil { try await self.isLinkable(copy, in: workspace) }
    }
}
