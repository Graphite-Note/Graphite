/**
 * File: FileTreeRowBlocksTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The file tree's blocks hold every row in order, stay small, and keep their rows as others come and go.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import XCTest
@testable import GraphiteUI

final class FileTreeRowBlocksTests: XCTestCase {
    private struct Row: Identifiable, Equatable { let id: String }

    private func rows(_ count: Int, inside folder: String) -> [Row] {
        (0..<count).map { number in Row(id: "\(folder)/Lecture \(number).md") }
    }

    func testTheBlocksHoldEveryRowInItsOrder() {
        for count in [0, 1, 2, 300, 7_000] {
            let rows = rows(count, inside: "Course")
            let blocks = FileTreeRowBlock.blocks(of: rows)
            XCTAssertEqual(blocks.flatMap(\.rows), rows)
            XCTAssertFalse(blocks.contains { block in block.rows.isEmpty })
            XCTAssertEqual(Set(blocks.map(\.id)).count, blocks.count)
        }
    }

    /// A row on screen is found by counting its block's rows, so none may hold a large part of a large folder.
    func testNoBlockOfALargeFolderIsLong() {
        let blocks = FileTreeRowBlock.blocks(of: rows(7_000, inside: "Pictures"))
        XCTAssertGreaterThan(blocks.count, 30)
        XCTAssertLessThan(blocks.map(\.rows.count).max() ?? .max, 1_400)
    }

    func testAFolderThatOpensLeavesTheRowsAfterItInTheirBlocks() {
        let closed = rows(3_000, inside: "Course")
        let opened = Array(closed[..<1_000]) + rows(2_000, inside: "Course/Slides") + Array(closed[1_000...])
        let before = blockOfEachRow(FileTreeRowBlock.blocks(of: closed)), after = blockOfEachRow(FileTreeRowBlock.blocks(of: opened))
        let movedRowCount = closed.count { row in before[row.id] != after[row.id] }
        XCTAssertLessThan(movedRowCount, 700) // Those up to the end of the block the folder is in.
    }

    /// A file that comes first takes the first block's place, not its name.
    func testARowAddedAtTheTopMovesNoOther() {
        let rows = rows(1_000, inside: "Course")
        let before = blockOfEachRow(FileTreeRowBlock.blocks(of: rows))
        let after = blockOfEachRow(FileTreeRowBlock.blocks(of: [Row(id: "A new note.md")] + rows))
        XCTAssertLessThanOrEqual(rows.count { row in before[row.id] != after[row.id] }, FileTreeRowBlock.blocks(of: rows)[0].rows.count)
    }

    private func blockOfEachRow(_ blocks: [FileTreeRowBlock<Row>]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: blocks.flatMap { block in block.rows.map { row in (row.id, block.id) } })
    }
}
