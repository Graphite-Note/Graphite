/**
 * File: ConflictVersionTrackerTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The files with kept versions are found, marked, moved and forgotten by the tracker alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// The tracker alone, over a folder's path and `FakeConflictVersionStore`: no workspace is made.
@MainActor
final class ConflictVersionTrackerTests: XCTestCase {
    private let lecture = try! VaultPath("Course/Lecture.md")
    private let syllabus = try! VaultPath("Syllabus.md")

    private func makeTracker() throws -> (tracker: ConflictVersionTracker, store: FakeConflictVersionStore, root: URL) {
        let root = try TemporaryVault.make(prefix: "ConflictVersionTracker", for: self).root
        let store = try FakeConflictVersionStore()
        let tracker = ConflictVersionTracker(vaultRoot: { root })
        tracker.store = store
        return (tracker, store, root)
    }

    func testOnlyTheFileWithAKeptVersionIsMarked() async throws {
        let (tracker, store, root) = try makeTracker()
        try store.addVersion(of: lecture.url(in: root), contents: Data("from the Mac".utf8), deviceName: "MacBook", modified: .now)
        tracker.check([lecture, syllabus])
        try await waitUntil("both files are asked about") { tracker.checkTask == nil }
        XCTAssertEqual(tracker.conflictedPaths, [lecture])
        XCTAssertFalse(store.wasEverAskedOnTheMainThread)
    }

    func testAListedFileIsAskedAboutOnceAndAChangedOneAgain() async throws {
        let (tracker, store, _) = try makeTracker()
        tracker.check(listedFiles: [syllabus])
        try await waitUntil("the listed file is asked about") { tracker.checkTask == nil }
        tracker.check(listedFiles: [syllabus])
        tracker.checkRowShown(syllabus)
        XCTAssertNil(tracker.checkTask)
        XCTAssertEqual(store.pathsAskedAbout.count, 1)

        tracker.check([syllabus])
        try await waitUntil("the changed file is asked about again") { tracker.checkTask == nil }
        XCTAssertEqual(store.pathsAskedAbout.count, 2)
    }

    func testMarksFollowAMovedFolderAndLeaveWithADeletedOne() throws {
        let (tracker, _, _) = try makeTracker()
        tracker.mark(lecture, hasVersions: true)
        tracker.mark(syllabus, hasVersions: true)
        tracker.followMove(from: try VaultPath("Course"), to: try VaultPath("Physics"))
        XCTAssertEqual(tracker.conflictedPaths, [try VaultPath("Physics/Lecture.md"), syllabus])
        tracker.followMove(from: try VaultPath("Physics"), to: nil)
        XCTAssertEqual(tracker.conflictedPaths, [syllabus])
    }

    func testAnotherVaultStartsWithNothingOfTheLast() throws {
        let (tracker, _, _) = try makeTracker()
        tracker.mark(lecture, hasVersions: true)
        tracker.request = ConflictVersionsRequest(path: lecture)
        tracker.check([syllabus])
        tracker.forgetVault()
        XCTAssertEqual(tracker.conflictedPaths, [])
        XCTAssertEqual(tracker.pendingChecks, [])
        XCTAssertNil(tracker.request)
        XCTAssertNil(tracker.checkTask)
    }

    func testNothingIsAskedWhileNoVaultIsOpen() {
        let tracker = ConflictVersionTracker(vaultRoot: { nil })
        tracker.check([syllabus])
        tracker.check(listedFiles: [syllabus])
        tracker.checkRowShown(syllabus)
        XCTAssertEqual(tracker.pendingChecks, [])
        XCTAssertNil(tracker.checkTask)
    }
}
