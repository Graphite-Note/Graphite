import XCTest
@testable import GraphiteCore

final class FileRecoveryTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("FileRecovery-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testTakesSnapshotsAtMostOncePerIntervalAndSkipsRepeats() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Course/Lecture.md")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(try store.takeSnapshot(of: "one", for: path, at: start, minimumInterval: 300))
        XCTAssertFalse(try store.takeSnapshot(of: "two", for: path, at: start.addingTimeInterval(60), minimumInterval: 300), "Too soon.")
        XCTAssertFalse(try store.takeSnapshot(of: "one", for: path, at: start.addingTimeInterval(600), minimumInterval: 300), "Same text.")
        XCTAssertTrue(try store.takeSnapshot(of: "three", for: path, at: start.addingTimeInterval(600), minimumInterval: 300))
        let snapshots = try store.snapshots(for: path)
        XCTAssertEqual(try snapshots.map { snapshot in try store.text(of: snapshot) }, ["three", "one"], "Newest first.")
        XCTAssertEqual(snapshots.first?.date, start.addingTimeInterval(600))
        XCTAssertEqual(try store.recoverableNotes().map(\.path), [path])
    }

    /// The copies made before a folder is deleted share one flush of the drive's cache.
    func testCopiesTakenWithOneFlushForAllAreAllThere() throws {
        let store = FileRecoveryStore(directory: directory)
        store.flushToPermanentStorage() // Nothing copied yet: nothing to flush.
        let paths = try (0..<20).map { number in try VaultPath("Course/Lecture \(number).md") }
        XCTAssertEqual(store.takeSnapshots(of: paths.map { path in (path, "Text of \(path.name)") }, at: .now), paths.count)
        store.flushToPermanentStorage()
        for path in paths { XCTAssertEqual(try store.snapshots(for: path).map { snapshot in try store.text(of: snapshot) }, ["Text of \(path.name)"]) }
        XCTAssertEqual(try store.recoverableNotes().count, paths.count)

        // The same text and a blank one are not copied, as `takeSnapshot` does not.
        let blank = try VaultPath("Course/Blank.md")
        XCTAssertEqual(store.takeSnapshots(of: [(paths[0], "Text of \(paths[0].name)"), (blank, " \n"), (paths[1], "changed")], at: .now.addingTimeInterval(1)), 1)
        XCTAssertEqual(try store.snapshots(for: paths[1]).map { snapshot in try store.text(of: snapshot) }, ["changed", "Text of \(paths[1].name)"])
        XCTAssertEqual(try store.snapshots(for: blank), [])
        let leftFiles = try XCTUnwrap(FileManager.default.enumerator(atPath: directory.path)).compactMap { name in name as? String }
        XCTAssertFalse(leftFiles.contains { name in name.hasSuffix(".tmp") }, "Nothing is left of the writing.")
    }

    /// Copies of one moment have one name: each gets a number of its own, and a full history lets its oldest go.
    func testNotesCopiedTogetherKeepEarlierCopiesOfTheSameMomentAndTheNewest() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Course/Lecture.md"), date = Date(timeIntervalSince1970: 1_800_000_000)
        for number in 0..<FileRecoveryStore.maximumSnapshotsPerNote {
            XCTAssertEqual(store.takeSnapshots(of: [(path, "version \(number)")], at: date), 1)
        }
        XCTAssertEqual(store.takeSnapshots(of: [(path, "the last")], at: date), 1)
        let texts = try store.snapshots(for: path).map { snapshot in try store.text(of: snapshot) }
        XCTAssertEqual(texts.count, FileRecoveryStore.maximumSnapshotsPerNote)
        XCTAssertEqual(texts.first, "the last")
        XCTAssertFalse(texts.contains("version 0"))
    }

    /// Copies whose folder does not say which note it is of are not found again, so a name lost or damaged is written anew.
    func testANameThatIsMissingOrDamagedIsWrittenWithTheNextCopy() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Course/Lecture.md")
        try store.takeSnapshot(of: "one", for: path, minimumInterval: 0)
        let name = try XCTUnwrap(store.snapshots(for: path).first).location.deletingLastPathComponent().appendingPathComponent("path.txt")
        try Data("Course/Lec".utf8).write(to: name)
        try store.takeSnapshot(of: "two", for: path, minimumInterval: 0)
        XCTAssertEqual(try store.recoverableNotes().map(\.path), [path])
        try FileManager.default.removeItem(at: name)
        try store.takeSnapshot(of: "three", for: path, minimumInterval: 0)
        XCTAssertEqual(try store.recoverableNotes().map(\.path), [path])
        XCTAssertEqual(try store.snapshots(for: path).count, 3)
    }

    func testSkipsBlankTextAndIgnoresSnapshotsDatedInTheFuture() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("New note.md")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(try store.takeSnapshot(of: "", for: path, at: start, minimumInterval: 0), "A note just created has nothing to recover.")
        XCTAssertFalse(try store.takeSnapshot(of: " \n\t", for: path, at: start, minimumInterval: 0))
        XCTAssertTrue(try store.recoverableNotes().isEmpty)

        // A copy taken while the clock was a day ahead.
        XCTAssertTrue(try store.takeSnapshot(of: "ahead", for: path, at: start.addingTimeInterval(86_400), minimumInterval: 300))
        XCTAssertTrue(try store.takeSnapshot(of: "now", for: path, at: start, minimumInterval: 300))
        XCTAssertEqual(try store.snapshots(for: path).count, 2)
    }

    /// Without the interval every save took a copy, and 200 saves push out all that was kept before the clock was wrong.
    func testACopyDatedInTheFutureDoesNotEndTheInterval() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try store.takeSnapshot(of: "ahead", for: path, at: start.addingTimeInterval(86_400), minimumInterval: 300)
        XCTAssertTrue(try store.takeSnapshot(of: "now", for: path, at: start, minimumInterval: 300))
        XCTAssertFalse(try store.takeSnapshot(of: "a second later", for: path, at: start.addingTimeInterval(1), minimumInterval: 300))
        XCTAssertFalse(try store.takeSnapshot(of: "now", for: path, at: start.addingTimeInterval(400), minimumInterval: 300), "Same text.")
        XCTAssertTrue(try store.takeSnapshot(of: "later", for: path, at: start.addingTimeInterval(400), minimumInterval: 300))
        XCTAssertEqual(try store.snapshots(for: path).count, 3)
    }

    /// A copy's name rounds its time up to a millisecond, which must not make the next copy look taken before it.
    func testACopyTakenWithinTheSameMillisecondIsKept() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md")
        let instant = Date(timeIntervalSince1970: 1_800_000_000.0006)
        XCTAssertTrue(try store.takeSnapshot(of: "first", for: path, at: instant, minimumInterval: 0))
        XCTAssertTrue(try store.takeSnapshot(of: "second", for: path, at: instant, minimumInterval: 0))
        XCTAssertFalse(try store.takeSnapshot(of: "third", for: path, at: instant, minimumInterval: 300))
    }

    /// The copy just taken was removed again as the oldest, though it was said to be taken: a note replaced after it had none.
    func testANewCopyStaysBesideAFullHistoryDatedInTheFuture() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md")
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        for number in 0..<FileRecoveryStore.maximumSnapshotsPerNote {
            try store.takeSnapshot(of: "future \(number)", for: path, at: instant.addingTimeInterval(100_000 + Double(number)), minimumInterval: 0)
        }

        XCTAssertTrue(try store.takeSnapshot(of: "today", for: path, at: instant, minimumInterval: 0))

        let snapshots = try store.snapshots(for: path)
        XCTAssertEqual(snapshots.count, FileRecoveryStore.maximumSnapshotsPerNote)
        XCTAssertEqual(try snapshots.last.map(store.text(of:)), "today")
    }

    /// Reading a long history for old copies held every other copy back, also one the app's windows waited for.
    func testLookingForOldCopiesHoldsNoOtherCopyBackWhenNoneIsOld() async throws {
        let store = FileRecoveryStore(directory: directory)
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        try store.takeSnapshot(of: "text", for: try VaultPath("Lecture.md"), at: instant, minimumInterval: 0)
        let hasLooked = expectation(description: "The look ended while a copy was being taken.")
        let mayEndCopy = DispatchSemaphore(value: 0)
        let copyBegan = expectation(description: "A copy is being taken.")
        DispatchQueue.global().async {
            FileRecoveryStore.mutationLock.lock()
            copyBegan.fulfill()
            mayEndCopy.wait()
            FileRecoveryStore.mutationLock.unlock()
        }
        await fulfillment(of: [copyBegan], timeout: 10)
        DispatchQueue.global().async {
            do {
                try store.pruneSnapshots(olderThan: 60, now: instant)
            } catch {
                XCTFail("Looking for old copies failed: \(error)")
            }
            hasLooked.fulfill()
        }
        await fulfillment(of: [hasLooked], timeout: 10)
        mayEndCopy.signal()
        XCTAssertEqual(try store.snapshots(for: try VaultPath("Lecture.md")).count, 1)
    }

    func testPruningLeavesAloneWhatItCannotList() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md")
        try store.takeSnapshot(of: "kept", for: path, minimumInterval: 0)
        let unlistable = directory.appendingPathComponent("not a folder")
        try Data("a person's text".utf8).write(to: unlistable)
        try store.pruneSnapshots(olderThan: 86_400)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unlistable.path), "What cannot be listed is not empty.")
        XCTAssertEqual(try store.snapshots(for: path).count, 1)
    }

    /// A full disk refuses the new path: the copies must stay under the old one, where they are listed and found.
    func testAMoveWhoseNewPathCannotBeWrittenKeepsTheCopiesWhereTheyAreFound() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Old.md"), moved = try VaultPath("New.md")
        try store.takeSnapshot(of: "kept", for: path, minimumInterval: 0)
        let noteDirectory = try XCTUnwrap(store.snapshots(for: path).first).location.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: noteDirectory.path)
        XCTAssertThrowsError(try store.moveSnapshots(from: path, to: moved))
        let listedPath = try XCTUnwrap(store.recoverableNotes().first).path
        let foundCopies = try store.snapshots(for: listedPath)
        for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) { // So tearDown can remove them.
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.appendingPathComponent(name).path)
        }
        XCTAssertEqual(try foundCopies.map { copy in try store.text(of: copy) }, ["kept"])
    }

    /// The copy of a text that was replaced may be made after the copy of the text that replaced it.
    func testACopyOfAnEarlierTextMadeLaterIsListedBelowTheLastText() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md"), start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(store.takeSnapshots(of: [(path, "last")], at: start.addingTimeInterval(1)), 1)
        XCTAssertTrue(try store.takeSnapshot(of: "before", for: path, at: start, minimumInterval: 300))
        XCTAssertEqual(try store.snapshots(for: path).map { copy in try store.text(of: copy) }, ["last", "before"])
    }

    func testWhatACrashLeftOfACopyIsRemovedADayLater() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md"), start = Date(timeIntervalSince1970: 1_800_000_000)
        try store.takeSnapshot(of: "kept", for: path, at: start, minimumInterval: 0)
        let noteDirectory = try XCTUnwrap(store.snapshots(for: path).first).location.deletingLastPathComponent()
        let leftover = noteDirectory.appendingPathComponent(".\(UUID().uuidString).tmp")
        try Data("half a".utf8).write(to: leftover)
        try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: leftover.path)

        try store.pruneSnapshots(olderThan: 86_400 * 7, now: start.addingTimeInterval(3_600))
        XCTAssertTrue(FileManager.default.fileExists(atPath: leftover.path), "It may still be written.")
        try store.pruneSnapshots(olderThan: 86_400 * 7, now: start.addingTimeInterval(86_400 * 2))
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.path))
        XCTAssertEqual(try store.snapshots(for: path).map { copy in try store.text(of: copy) }, ["kept"])
        XCTAssertEqual(try store.recoverableNotes().map(\.path), [path])
    }

    func testPrunesOldSnapshotsAndFollowsMoves() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Old.md")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try store.takeSnapshot(of: "old", for: path, at: start, minimumInterval: 0)
        try store.takeSnapshot(of: "recent", for: path, at: start.addingTimeInterval(86_400 * 6), minimumInterval: 0)
        try store.pruneSnapshots(olderThan: 86_400 * 7, now: start.addingTimeInterval(86_400 * 8))
        XCTAssertEqual(try store.snapshots(for: path).map { snapshot in try store.text(of: snapshot) }, ["recent"])

        let moved = try VaultPath("Folder/New.md")
        try store.moveSnapshots(from: path, to: moved)
        XCTAssertTrue(try store.snapshots(for: path).isEmpty)
        XCTAssertEqual(try store.snapshots(for: moved).count, 1)
        XCTAssertEqual(try store.recoverableNotes().map(\.path), [moved])

        try store.pruneSnapshots(olderThan: 60, now: start.addingTimeInterval(86_400 * 30))
        XCTAssertTrue(try store.recoverableNotes().isEmpty, "A note left without snapshots is forgotten.")
    }

    func testKeepsAtMostTheNewestSnapshots() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Busy.md")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0..<(FileRecoveryStore.maximumSnapshotsPerNote + 5) {
            try store.takeSnapshot(of: "version \(index)", for: path, at: start.addingTimeInterval(Double(index)), minimumInterval: 0)
        }
        let snapshots = try store.snapshots(for: path)
        XCTAssertEqual(snapshots.count, FileRecoveryStore.maximumSnapshotsPerNote)
        XCTAssertEqual(try store.text(of: try XCTUnwrap(snapshots.first)), "version \(FileRecoveryStore.maximumSnapshotsPerNote + 4)")
    }

    func testSnapshotsFollowAMovedFolder() throws {
        let store = FileRecoveryStore(directory: directory)
        let first = try VaultPath("Course/Week 1.md"), second = try VaultPath("Course/Deep/Week 2.md"), other = try VaultPath("Other.md")
        for path in [first, second, other] { try store.takeSnapshot(of: path.name, for: path, minimumInterval: 0) }
        try store.followMove(from: try VaultPath("Course"), to: try VaultPath("Signals"))
        XCTAssertEqual(Set(try store.recoverableNotes().map(\.path.rawValue)), ["Signals/Week 1.md", "Signals/Deep/Week 2.md", "Other.md"])
        XCTAssertEqual(try store.snapshots(for: try VaultPath("Signals/Deep/Week 2.md")).map { snapshot in try store.text(of: snapshot) }, ["Week 2.md"])
    }

    func testDifferentSnapshotsInTheSameMillisecondRemainRecoverable() throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md")
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        for text in ["first version", "second version", "third version"] {
            XCTAssertTrue(try store.takeSnapshot(of: text, for: path, at: instant, minimumInterval: 0))
        }
        let snapshots = try store.snapshots(for: path)
        XCTAssertEqual(try snapshots.map { snapshot in try store.text(of: snapshot) },
                       ["third version", "second version", "first version"])
        XCTAssertTrue(snapshots.allSatisfy { snapshot in snapshot.date == instant })
        XCTAssertFalse(try store.takeSnapshot(of: "third version", for: path, at: instant, minimumInterval: 0))
    }

    func testMovingHistoryPreservesDifferentSnapshotsWithMatchingDates() throws {
        let store = FileRecoveryStore(directory: directory)
        let source = try VaultPath("Old.md"), destination = try VaultPath("New.md")
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        try store.takeSnapshot(of: "old name's history", for: source, at: instant, minimumInterval: 0)
        try store.takeSnapshot(of: "old name's latest version", for: source, at: instant, minimumInterval: 0)
        try store.takeSnapshot(of: "previously deleted note's history", for: destination, at: instant, minimumInterval: 0)

        try store.moveSnapshots(from: source, to: destination)

        XCTAssertTrue(try store.snapshots(for: source).isEmpty)
        let snapshots = try store.snapshots(for: destination)
        XCTAssertEqual(try snapshots.map { snapshot in try store.text(of: snapshot) },
                       ["old name's latest version", "old name's history", "previously deleted note's history"])
        XCTAssertTrue(snapshots.allSatisfy { snapshot in snapshot.date == instant })
        XCTAssertEqual(try store.recoverableNotes().map(\.path), [destination])
    }

    func testConcurrentSnapshotsWithTheSameDateKeepEveryVersion() async throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md")
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        let versions = (0..<8).map { number in "recoverable version \(number)" }
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for version in versions {
                group.addTask { try store.takeSnapshot(of: version, for: path, at: instant, minimumInterval: 0) }
            }
            for try await didWrite in group { XCTAssertTrue(didWrite) }
        }
        let snapshots = try store.snapshots(for: path)
        XCTAssertEqual(snapshots.count, versions.count)
        XCTAssertEqual(Set(try snapshots.map { snapshot in try store.text(of: snapshot) }), Set(versions))
    }

    func testConcurrentSnapshotsRespectTheMinimumInterval() async throws {
        let store = FileRecoveryStore(directory: directory)
        let path = try VaultPath("Lecture.md")
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        let body = String(repeating: "lecture content\n", count: 20_000)
        var writtenCount = 0
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for versionNumber in 0..<8 {
                group.addTask {
                    try store.takeSnapshot(of: "version \(versionNumber)\n" + body, for: path, at: instant, minimumInterval: 300)
                }
            }
            for try await didWrite in group where didWrite { writtenCount += 1 }
        }
        XCTAssertEqual(writtenCount, 1)
        XCTAssertEqual(try store.snapshots(for: path).count, 1)
    }

    /// Two windows of one vault each have their own store.
    func testStoresOfTheSameVaultRespectTheIntervalTogether() async throws {
        let path = try VaultPath("Lecture.md")
        let instant = Date(timeIntervalSince1970: 1_800_000_000)
        let body = String(repeating: "lecture content\n", count: 20_000)
        let directory = try XCTUnwrap(directory)
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for versionNumber in 0..<8 {
                group.addTask {
                    try FileRecoveryStore(directory: directory)
                        .takeSnapshot(of: "version \(versionNumber)\n" + body, for: path, at: instant, minimumInterval: 300)
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(try FileRecoveryStore(directory: directory).snapshots(for: path).count, 1)
    }
}
