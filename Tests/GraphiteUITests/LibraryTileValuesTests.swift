/**
 * File: LibraryTileValuesTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: A tile that reads one path's value is told of that path's changes, and of no other's.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Observation
import XCTest
@testable import GraphiteUI
import GraphiteCore

@MainActor
final class LibraryTileValuesTests: XCTestCase {
    private final class Told: @unchecked Sendable { var count = 0 }

    /// How often a reader of `path` was told while `change` ran; a reader is told once, as a view that then reads again.
    private func timesTold(of path: VaultPath, in values: LibraryTileValues<Int>, during change: () -> Void) -> Int {
        let told = Told()
        withObservationTracking { _ = values[path] } onChange: { told.count += 1 }
        change()
        return told.count
    }

    func testAReaderIsToldOfItsOwnPathAlone() throws {
        let values = LibraryTileValues<Int>()
        let read = try VaultPath("Course"), other = try VaultPath("Other")
        XCTAssertEqual(timesTold(of: read, in: values) { values[other] = 4 }, 0)
        XCTAssertEqual(timesTold(of: read, in: values) { values[other] = nil }, 0)
        XCTAssertEqual(timesTold(of: read, in: values) { values[read] = 3 }, 1, "The first value of a path read before it had one.")
        XCTAssertEqual(values[read], 3)
        XCTAssertEqual(timesTold(of: read, in: values) { values[read] = nil }, 1)
        XCTAssertNil(values[read])
        XCTAssertEqual(timesTold(of: read, in: values) { values[read] = 5 }, 1, "And again, after it was taken away.")
    }

    func testAReaderWithoutAValueIsToldWhenAllAreForgottenSoItReadsTheNextOne() throws {
        let values = LibraryTileValues<Int>()
        let read = try VaultPath("Course")
        XCTAssertEqual(timesTold(of: read, in: values) { values.removeAll() }, 1)
        XCTAssertEqual(timesTold(of: read, in: values) { values[read] = nil }, 1)
        XCTAssertEqual(timesTold(of: read, in: values) { values[read] = 1 }, 1)
    }

    func testOnlyPathsWithAValueAreCounted() throws {
        let values = LibraryTileValues<Int>()
        let first = try VaultPath("First"), second = try VaultPath("Second")
        XCTAssertNil(values[first])
        XCTAssertTrue(values.isEmpty)
        values[second] = 2
        XCTAssertEqual(values.paths, [second])
        XCTAssertEqual(values.count, 1)
        values.removeAll()
        XCTAssertTrue(values.isEmpty)
        XCTAssertNil(values[second])
    }

    /// A cell asks at each of its updates, and is told once for each change.
    func testAFollowerIsToldOnceOfEachChangeOfTheTileItShows() async throws {
        let values = LibraryTileValues<Int>()
        let shown = try VaultPath("Shown"), other = try VaultPath("Other")
        let follower = LibraryTileValueFollower(), told = Told()
        for _ in 0..<3 { follower.follow(shown, in: values) { told.count += 1 } }
        values[other] = 1
        await settle()
        XCTAssertEqual(told.count, 0, "Another tile's value.")
        values[shown] = 2
        await settle()
        XCTAssertEqual(told.count, 1)
        values[shown] = 3
        await settle()
        XCTAssertEqual(told.count, 1, "The cell asks again as it updates.")
        follower.follow(shown, in: values) { told.count += 1 }
        values[shown] = nil
        await settle()
        XCTAssertEqual(told.count, 2)
    }

    func testAFollowerGivenAnotherTileIsNotToldOfTheOneBefore() async throws {
        let values = LibraryTileValues<Int>()
        let before = try VaultPath("Before"), shown = try VaultPath("Shown")
        let follower = LibraryTileValueFollower(), told = Told()
        follower.follow(before, in: values) { told.count += 1 }
        follower.follow(shown, in: values) { told.count += 10 }
        values[before] = 1
        await settle()
        XCTAssertEqual(told.count, 0)
        values[shown] = 1
        await settle()
        XCTAssertEqual(told.count, 10)
    }

    /// The turns a follower's call may take.
    private func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }
}
