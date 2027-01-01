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

import GraphiteCore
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

/// A list animates a row only within its section, so a list that changes keeps each row in its block.
final class FileTreeRowBlockCutterTests: XCTestCase {
    private struct Row: Identifiable, Equatable { let id: String }

    private func rows(_ count: Int, inside folder: String) -> [Row] {
        (0..<count).map { number in Row(id: "\(folder)/Lecture \(number).md") }
    }

    /// A folder of the Guide holds files that begin blocks in a long list: in a short one nothing is cut, so the folders
    /// below it move down rather than fade out where they stand (F1).
    func testAShortListIsOneBlockHoweverItsFoldersOpen() {
        var cutter = FileTreeRowBlockCutter()
        let closed = [Row(id: "1 Learn Graphite"), Row(id: "2 What Graphite can do"), Row(id: "Everything you can learn.md")]
        let inside = [Row(id: "1 Learn Graphite/Learn Graphite.md"), Row(id: "1 Learn Graphite/Lesson 5 - Linking notes.md")]
        let first = cutter.blocks(of: closed)
        let opened = cutter.blocks(of: [closed[0]] + inside + closed.dropFirst())
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(opened.map(\.id), first.map(\.id))
    }

    func testRowsThatStayKeepTheirBlocksAsOthersComeAndGo() {
        var cutter = FileTreeRowBlockCutter()
        var list = rows(3_000, inside: "Course")
        var before = blockOfEachRow(cutter.blocks(of: list))
        list.insert(contentsOf: rows(200, inside: "Course/Slides"), at: 1_000)
        var after = blockOfEachRow(cutter.blocks(of: list))
        XCTAssertFalse(before.contains { row, block in after[row] != block })
        // Every block's first row goes: each block keeps its name.
        before = after
        let firstRows = Set(cutter.blocks(of: list).compactMap { block in block.rows.first?.id })
        list.removeAll { row in firstRows.contains(row.id) }
        let blocks = cutter.blocks(of: list)
        after = blockOfEachRow(blocks)
        XCTAssertEqual(blocks.flatMap(\.rows), list)
        XCTAssertFalse(after.contains { row, block in before[row] != block })
    }

    func testABlockGrownTooLongIsCutAgain() {
        var cutter = FileTreeRowBlockCutter()
        let folder = [Row(id: "Pictures")]
        XCTAssertEqual(cutter.blocks(of: folder).count, 1)
        let opened = folder + rows(1_000, inside: "Pictures")
        let blocks = cutter.blocks(of: opened)
        XCTAssertGreaterThan(blocks.count, 3)
        XCTAssertEqual(blocks.flatMap(\.rows), opened)
    }

    func testRowsSortedAnotherWayAreCutAfresh() {
        var cutter = FileTreeRowBlockCutter()
        let list = rows(3_000, inside: "Course")
        _ = cutter.blocks(of: list)
        let reversed = Array(list.reversed())
        let blocks = cutter.blocks(of: reversed)
        XCTAssertEqual(blocks.flatMap(\.rows), reversed)
        XCTAssertLessThanOrEqual(blocks.map(\.rows.count).max() ?? .max, FileTreeRowBlockCutter.longestKeptBlock)
    }

    func testOnlyAFewRowsOfAListTravel() {
        XCTAssertTrue(FileTreeRowMotion.animates(from: 10, to: 11, rootChanged: true))
        XCTAssertTrue(FileTreeRowMotion.animates(from: 24_000, to: 24_030, rootChanged: false))
        XCTAssertFalse(FileTreeRowMotion.animates(from: 24_000, to: 24_001, rootChanged: true))
        XCTAssertFalse(FileTreeRowMotion.animates(from: 10, to: 7_010, rootChanged: false))
        XCTAssertFalse(FileTreeRowMotion.animates(from: 0, to: 20, rootChanged: true)) // The first listing.
        XCTAssertFalse(FileTreeRowMotion.animates(from: 20, to: 0, rootChanged: true))
    }

    private func blockOfEachRow(_ blocks: [FileTreeRowBlock<Row>]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: blocks.flatMap { block in block.rows.map { row in (row.id, block.id) } })
    }
}

/// A folder's rows fade in once there is room for them, and fade out before the rows below move up.
final class FileTreeRowMotionTests: XCTestCase {
    private func rows(_ names: [String]) throws -> [FileTreeRow] {
        try names.map { name in
            FileTreeRow(entry: VaultEntry(path: try VaultPath(name), isDirectory: false, size: 0, modified: .distantPast), depth: 0)
        }
    }

    func testRowsThatArriveWaitLongerTheFartherDownTheyAre() throws {
        let delays = try FileTreeRowMotion.arrivalDelays(from: rows(["A", "D"]), to: rows(["A", "B", "C", "D"]))
        let first = try XCTUnwrap(delays[VaultPath("B")])
        let second = try XCTUnwrap(delays[VaultPath("C")])
        XCTAssertEqual(delays.count, 2)
        XCTAssertGreaterThan(second, first)
        XCTAssertLessThan(second, FileTreeRowMotion.secondsRowsArrive)
    }

    func testOnlyManyRowsInANewOrderFade() throws {
        let ascending = try rows(["A", "B", "C", "D", "E"])
        XCTAssertTrue(try FileTreeRowMotion.isResorted(from: ascending, to: rows(["E", "D", "C", "B", "A"])))
        // One row moved to the top travels there.
        XCTAssertFalse(try FileTreeRowMotion.isResorted(from: ascending, to: rows(["E", "A", "B", "C", "D"])))
        XCTAssertFalse(try FileTreeRowMotion.isResorted(from: ascending, to: rows(["A", "C", "E"])))
    }

    func testAPathThatComesTwiceWaitsOnce() throws {
        let delays = try FileTreeRowMotion.arrivalDelays(from: rows(["A"]), to: rows(["A", "B", "B"]))
        XCTAssertEqual(delays.count, 1)
    }

    func testRowsTakenAwayFadeBeforeTheOthersMove() throws {
        let closed = try rows(["A", "D"])
        let opened = try rows(["A", "B", "C", "D"])
        XCTAssertEqual(FileTreeRowMotion.leaving(from: opened, to: closed), [try VaultPath("B"), try VaultPath("C")])
        XCTAssertEqual(FileTreeRowMotion.leaving(from: closed, to: opened), [])
        // A file renamed without moving: its new name is where the old one was.
        XCTAssertEqual(try FileTreeRowMotion.leaving(from: closed, to: rows(["A", "E"])), [])
        // Renamed to another place in the order, the rows between move over the old name's place.
        XCTAssertEqual(try FileTreeRowMotion.leaving(from: rows(["A", "C", "D"]), to: rows(["C", "D", "E"])), [try VaultPath("A")])
    }
}
