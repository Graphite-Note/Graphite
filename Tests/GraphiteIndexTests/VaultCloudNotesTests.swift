/**
 * File: VaultCloudNotesTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Notes the index found in the cloud are asked for and read once they arrive, so a base's property filter
 *              finds them without the note being opened (Docs/Bases-speed-todo.md section 1).
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 30/12/2026
 */

import Foundation
import XCTest
import Synchronization
import GRDB
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class VaultCloudNotesTests: XCTestCase {
    func testANoteInTheCloudIsAskedForAndReachesAPropertyFilterOnceItArrives() async throws {
        let vault = try TemporaryVault.make(prefix: "CloudNotesVault", for: self).root
        try Data("---\ntype: restaurant\n---\nMade on another device.\n".utf8).write(to: vault.appendingPathComponent("Sushi.md"))
        try Data("---\ntype: restaurant\n---\nOn this device.\n".utf8).write(to: vault.appendingPathComponent("Pizza.md"))
        try Data("%PDF-1.4\n".utf8).write(to: vault.appendingPathComponent("Menu.pdf"))
        let inTheCloud = Mutex<Set<String>>(["Sushi.md", "Menu.pdf"])
        let askedFor = Mutex<[String]>([])
        let status = CloudFileStatus(isNotDownloaded: { location in inTheCloud.withLock { names in names.contains(location.lastPathComponent) } },
                                     isDatalessPlaceholder: { location in inTheCloud.withLock { names in names.contains(location.lastPathComponent) } },
                                     requestDownload: { location in askedFor.withLock { names in names.append(location.lastPathComponent) } })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)
        let restaurants = BaseRecordPrefilter(requirements: [.hasAnyProperty(["type"])])
        func restaurantNames() async throws -> [String] { try await index.baseRecords(matching: restaurants).records.map(\.path.rawValue) }
        let restaurantsBefore = try await restaurantNames()
        XCTAssertEqual(restaurantsBefore, ["Pizza.md"], "A note in the cloud has no properties in the index.")

        let notes = try await index.notesInTheCloud()
        XCTAssertEqual(notes, [try VaultPath("Sushi.md")], "Only notes are asked for, never a PDF.")
        index.requestDownloads(of: notes, root: vault)
        XCTAssertEqual(askedFor.withLock { names in names }, ["Sushi.md"])
        let beforeArrival = try await index.readNotesNowOnThisDevice(notes, root: vault)
        XCTAssertNil(beforeArrival, "Nothing is read while the note is still in the cloud.")

        inTheCloud.withLock { names in _ = names.remove("Sushi.md") }
        let arrivalOrNothing = try await index.readNotesNowOnThisDevice(notes, root: vault)
        let arrival = try XCTUnwrap(arrivalOrNothing)

        XCTAssertEqual(arrival.notes, notes)
        XCTAssertTrue(arrival.change.changedStructure, "Its properties came, so bases and the property list follow.")
        let restaurantsAfter = try await restaurantNames()
        XCTAssertEqual(restaurantsAfter, ["Pizza.md", "Sushi.md"])
        let notesStillInTheCloud = try await index.notesInTheCloud()
        XCTAssertEqual(notesStillInTheCloud, [])
    }

    /// HUNT-2026: SQLite moved its log into the index at nearly every batch of thousands of arriving notes, writing the same pages
    /// again and again, and the notes came in no order, so that each batch touched most pages of the links. As in a scan, SQLite now
    /// moves its log seldom until the last of them is in, by its own number afterwards, and the notes come in the order of their paths.
    func testManyNotesArrivingTogetherAreAllReadAndSQLitesOwnNumberOfPagesIsPutBack() async throws {
        let vault = try TemporaryVault.make(prefix: "ManyCloudNotesVault", for: self).root
        let noteCount = VaultIndex.maximumBatchFileCount * 2 + 3
        for number in 0..<noteCount { try Data("Text \(number) from [[Another device]].\n".utf8).write(to: vault.appendingPathComponent("Note \(number).md")) }
        let isInTheCloud = Mutex(true)
        let isAway: @Sendable (URL) -> Bool = { _ in isInTheCloud.withLock { value in value } }
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"),
                                   cloudFileStatus: CloudFileStatus(isNotDownloaded: isAway, isDatalessPlaceholder: isAway, requestDownload: { _ in }))
        _ = try await index.reconcile(root: vault)
        let notes = try await index.notesInTheCloud()
        XCTAssertEqual(notes.count, noteCount)
        isInTheCloud.withLock { value in value = false }

        let arrival = try await index.readNotesNowOnThisDevice(notes, root: vault)

        XCTAssertEqual(arrival?.notes.count, noteCount)
        let texts = try await index.databasePool.read { database in try Set(String.fetchAll(database, sql: "SELECT body FROM search")) }
        XCTAssertEqual(texts, Set((0..<noteCount).map { number in "Text \(number) from [[Another device]].\n" }))
        let sources = try await index.databasePool.read { database in try String.fetchAll(database, sql: "SELECT source FROM links ORDER BY rowid") }
        XCTAssertEqual(sources, (0..<noteCount).map { number in "Note \(number).md" }.sorted(), "Written in the order of their paths, as by a scan.")
        let checkpointPageCount = try await index.databasePool.writeWithoutTransaction { database in try Int.fetchOne(database, sql: "PRAGMA wal_autocheckpoint") }
        XCTAssertEqual(checkpointPageCount, 1_000)
    }

    func testBasesInTheCloudAreFoundWithoutTheOnesOnThisDevice() async throws {
        let vault = try TemporaryVault.make(prefix: "CloudBasesVault", for: self).root
        let base = Data("views:\n  - type: table\n    name: Table\n".utf8)
        for name in ["Courses.base", "Recipes.base"] { try base.write(to: vault.appendingPathComponent(name)) }
        try Data("%PDF-1.4\n".utf8).write(to: vault.appendingPathComponent("Menu.pdf"))
        let isAway: @Sendable (URL) -> Bool = { location in ["Recipes.base", "Menu.pdf"].contains(location.lastPathComponent) }
        let askedFor = Mutex<[String]>([])
        let status = CloudFileStatus(isNotDownloaded: isAway, isDatalessPlaceholder: isAway,
                                     requestDownload: { location in askedFor.withLock { names in names.append(location.lastPathComponent) } })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)

        let bases = try await index.basesInTheCloud(root: vault)
        index.requestDownloads(of: bases, root: vault)

        XCTAssertEqual(bases, [try VaultPath("Recipes.base")])
        XCTAssertEqual(askedFor.withLock { names in names }, ["Recipes.base"])
    }

    /// A copy of the vault, such as the separate program PostgreSQL Mirror makes, holds each of its notes, and `.markdown` is a note's extension too.
    func testNotesOfBothExtensionsAreCopiedWithTheirLinks() async throws {
        let vault = try TemporaryVault.make(prefix: "CopiedNotesVault", for: self).root
        for name in ["Paris.md", "Lyon.markdown"] {
            try Data("---\nnear: \"[[Paris]]\"\n---\n[[Paris]]\n".utf8).write(to: vault.appendingPathComponent(name))
        }
        try Data("{}".utf8).write(to: vault.appendingPathComponent("Board.canvas"))
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)

        let revisions = try await index.noteRevisions()
        XCTAssertEqual(revisions.keys.sorted(), ["Lyon.markdown", "Paris.md"])
        let links = try await index.resolvedLinks()
        XCTAssertEqual(links["Lyon.markdown"]?.map(\.destination), [try VaultPath("Paris.md"), try VaultPath("Paris.md")])
        XCTAssertEqual(links["Lyon.markdown"]?.map(\.isInProperties), [false, true])
    }

    /// Two windows on one vault look for the same notes, and the first one's reading left the other nothing to find.
    func testAnArrivedNoteIsReportedToTheWindowThatLooksSecond() async throws {
        let vault = try TemporaryVault.make(prefix: "CloudNotesVault", for: self).root
        try Data("---\ntype: restaurant\n---\n".utf8).write(to: vault.appendingPathComponent("Sushi.md"))
        let isInTheCloud = Mutex(true)
        let status = CloudFileStatus(isNotDownloaded: { _ in isInTheCloud.withLock { state in state } },
                                     isDatalessPlaceholder: { _ in isInTheCloud.withLock { state in state } }, requestDownload: { _ in })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)
        let notes = try await index.notesInTheCloud()
        isInTheCloud.withLock { state in state = false }

        let firstArrival = try await index.readNotesNowOnThisDevice(notes, root: vault)
        let secondArrival = try await index.readNotesNowOnThisDevice(notes, root: vault)

        XCTAssertEqual(firstArrival?.change.changedStructure, true)
        XCTAssertEqual(secondArrival?.change.changedStructure, true, "The other window's lists follow too.")
        let latestVersion = try XCTUnwrap(secondArrival?.version)
        let shownArrival = try await index.readNotesNowOnThisDevice(notes, root: vault, since: latestVersion)
        XCTAssertEqual(shownArrival?.change.changedStructure, false, "Once.")
    }

    /// HUNT-688: a note read and then sent to the cloud keeps its text; one changed on another device since, or marked to be
    /// read again, was counted as changed by every scan and asked of the file provider each time.
    func testANoteLeftInTheCloudThatWaitsToBeReadAgainIsNoChangeOfEachScan() async throws {
        let vault = try TemporaryVault.make(prefix: "CloudNotesVault", for: self).root
        let location = vault.appendingPathComponent("Sushi.md")
        try Data("salmon".utf8).write(to: location)
        let cloud = Mutex((isAway: false, providerQuestions: 0))
        let status = CloudFileStatus(isNotDownloaded: { _ in
            cloud.withLock { state in
                state.providerQuestions += 1
                return state.isAway
            }
        }, isDatalessPlaceholder: { _ in cloud.withLock { state in state.isAway } }, requestDownload: { _ in })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)
        try Data("salmon and mackerel".utf8).write(to: location)
        cloud.withLock { state in state = (true, 0) }

        let scanWhileAway = try await index.reconcile(root: vault)

        XCTAssertFalse(scanWhileAway.changedAnything)
        XCTAssertEqual(scanWhileAway.pendingContentFiles, 1)
        XCTAssertEqual(cloud.withLock { state in state.providerQuestions }, 0)
        let foundWhileAway = try await index.search("salmon")
        XCTAssertEqual(foundWhileAway.results.map(\.path.rawValue), ["Sushi.md"], "Its text stays as it was read.")

        cloud.withLock { state in state.isAway = false }
        let scanOnceBack = try await index.reconcile(root: vault)
        XCTAssertEqual(scanOnceBack.updatedFiles, 1)
        let foundOnceBack = try await index.search("mackerel")
        XCTAssertEqual(foundOnceBack.results.map(\.path.rawValue), ["Sushi.md"])
    }

    /// HUNT-680: a note that arrives keeps its size and dates, so only what the index read of it tells it from before.
    func testANoteThatArrivesIsNotTakenForTheOneThatWasInTheCloud() async throws {
        let vault = try TemporaryVault.make(prefix: "CloudNotesVault", for: self).root
        try Data("---\ntype: restaurant\n---\nMade on another device.\n".utf8).write(to: vault.appendingPathComponent("Sushi.md"))
        let isInTheCloud = Mutex(true)
        let status = CloudFileStatus(isNotDownloaded: { _ in isInTheCloud.withLock { isInTheCloud in isInTheCloud } },
                                     isDatalessPlaceholder: { _ in isInTheCloud.withLock { isInTheCloud in isInTheCloud } }, requestDownload: { _ in })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)
        let before = try await index.baseRecords(matching: BaseRecordPrefilter(), reusing: LoadedBaseRecords())
        XCTAssertEqual(before.batch.records.map(\.properties.count), [0])
        let revisionsBefore = try await index.noteRevisions()
        let foundInTheCloud = try await index.search("line:-absent")
        XCTAssertEqual(foundInTheCloud.results.map(\.path.rawValue), [], "The text of a note in the cloud is unknown, not empty.")

        isInTheCloud.withLock { isInTheCloud in isInTheCloud = false }
        _ = try await index.reconcile(root: vault)

        let after = try await index.baseRecords(matching: BaseRecordPrefilter(), reusing: before.loadedRecords)
        XCTAssertEqual(after.batch.records.first?.properties.map(\.key), ["type"])
        let revisionsAfter = try await index.noteRevisions()
        XCTAssertNotEqual(revisionsAfter["Sushi.md"], revisionsBefore["Sushi.md"], "A copy of the vault kept elsewhere takes the note again.")
        let foundOnThisDevice = try await index.search("line:-absent")
        XCTAssertEqual(foundOnThisDevice.results.map(\.path.rawValue), ["Sushi.md"])
    }

    /// While a vault downloads, each look asked the file provider about every note still in the cloud, up to 5,000 of them, and it
    /// can take tens of milliseconds for one. The file system's own mark says the same in one system call.
    func testALookAsksTheFileProviderOnlyAboutNotesWithoutTheMark() async throws {
        let vault = try TemporaryVault.make(prefix: "MarkedCloudNotesVault", for: self).root
        let noteCount = 5_000
        for number in 0..<noteCount { try Data("Text \(number)\n".utf8).write(to: vault.appendingPathComponent("Note \(number).md")) }
        let cloud = CountedCloud()
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: cloud.status)
        _ = try await index.reconcile(root: vault)
        let notes = try await index.notesInTheCloud()
        XCTAssertEqual(notes.count, noteCount)
        cloud.forgetQuestions()

        let lookWhileMarked = try await index.readNotesNowOnThisDevice(notes, root: vault)

        XCTAssertNil(lookWhileMarked)
        XCTAssertEqual(cloud.providerQuestions.count, 0, "A marked note waits without a question.")
        let notesStillInTheCloud = try await index.notesInTheCloud()
        XCTAssertEqual(notesStillInTheCloud.count, noteCount)

        // One note without the mark that the provider still has in the cloud, as an empty one can be.
        cloud.removeMark(of: "Note 7.md")
        for look in 1...2 {
            let lookWithoutTheMark = try await index.readNotesNowOnThisDevice(notes, root: vault)
            XCTAssertNil(lookWithoutTheMark, "The provider's word stands: the note is not read.")
            XCTAssertEqual(cloud.providerQuestions, Array(repeating: "Note 7.md", count: look), "It is asked about at each look.")
        }

        cloud.forgetQuestions()
        cloud.bring("Note 7.md")
        let arrival = try await index.readNotesNowOnThisDevice(notes, root: vault)
        XCTAssertEqual(arrival?.notes, [try VaultPath("Note 7.md")])
        XCTAssertEqual(Set(cloud.providerQuestions), ["Note 7.md"], "Only the note that arrived is asked about.")
        let found = try await index.search("\"Text 7\"")
        XCTAssertEqual(found.results.map(\.path.rawValue), ["Note 7.md"])
    }

    /// A note deleted on another device while it was still in the cloud has no mark, and no file that could arrive.
    func testANoteDeletedWhileInTheCloudLeavesTheIndexAtTheNextLook() async throws {
        let vault = try TemporaryVault.make(prefix: "DeletedCloudNoteVault", for: self).root
        let location = vault.appendingPathComponent("Sushi.md")
        try Data("salmon\n".utf8).write(to: location)
        let cloud = CountedCloud()
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: cloud.status)
        _ = try await index.reconcile(root: vault)
        let notes = try await index.notesInTheCloud()
        XCTAssertEqual(notes, [try VaultPath("Sushi.md")])
        try FileManager.default.removeItem(at: location)
        cloud.bring("Sushi.md") // Gone: neither marked nor in the cloud.

        let look = try await index.readNotesNowOnThisDevice(notes, root: vault)

        XCTAssertEqual(look?.notes, notes)
        XCTAssertEqual(look?.change.changedNames, true)
        let fileCount = try await index.databasePool.read { database in try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM files") }
        XCTAssertEqual(fileCount, 0)
    }

    /// The look ran on the index's own actor, so a save during it waited until every note had been looked at.
    func testASaveDoesNotWaitForALookAtNotesInTheCloud() async throws {
        let vault = try TemporaryVault.make(prefix: "LookingCloudNotesVault", for: self).root
        for name in ["Away.md", "Here.md"] { try Data("before\n".utf8).write(to: vault.appendingPathComponent(name)) }
        let isLookHeld = Mutex(false)
        let lookBegan = DispatchSemaphore(value: 0), saveIsIn = DispatchSemaphore(value: 0)
        let isAway: @Sendable (URL) -> Bool = { location in location.lastPathComponent == "Away.md" }
        let status = CloudFileStatus(isNotDownloaded: isAway, isDatalessPlaceholder: { location in
            if isAway(location), isLookHeld.withLock({ isHeld in isHeld }) {
                lookBegan.signal()
                _ = saveIsIn.wait(timeout: .now() + 10) // Only a look that keeps the save waiting takes this long.
            }
            return isAway(location)
        }, requestDownload: { _ in })
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)
        isLookHeld.withLock { isHeld in isHeld = true }

        let isLookOver = Mutex(false)
        let away = try VaultPath("Away.md"), here = try VaultPath("Here.md")
        let look = Task {
            let arrival = try await index.readNotesNowOnThisDevice([away], root: vault)
            isLookOver.withLock { isOver in isOver = true }
            return arrival?.notes
        }
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                lookBegan.wait()
                continuation.resume()
            }
        }
        try Data("saved during the look\n".utf8).write(to: vault.appendingPathComponent("Here.md"))
        _ = try await index.refreshReportingChange(paths: [here], root: vault)

        XCTAssertFalse(isLookOver.withLock { isOver in isOver }, "The save is in the index while the look is still going through its notes.")
        saveIsIn.signal()
        let notesRead = try await look.value
        XCTAssertNil(notesRead)
        let found = try await index.search("\"saved during\"")
        XCTAssertEqual(found.results.map(\.path.rawValue), ["Here.md"])
    }

    /// 5,000 notes that arrived together were read as one, and a save waited up to 18 seconds for its turn.
    func testASaveGetsItsTurnWhileNotesThatArrivedAreRead() async throws {
        let (vault, index, notes, arrivals) = try await vaultOfArrivedNotes(prefix: "ArrivedCloudNotesVault", partCount: 8)
        let isLookOver = Mutex(false)
        let look = Task {
            let arrival = try await index.readNotesNowOnThisDevice(notes, root: vault)
            isLookOver.withLock { isOver in isOver = true }
            return arrival
        }
        await arrivals.waitUntilTheFirstPartIsRead()
        let saved = try VaultPath("Saved.md")
        try Data("saved meanwhile\n".utf8).write(to: vault.appendingPathComponent("Saved.md"))
        arrivals.letTheFirstPartGoOn()
        _ = try await index.refreshReportingChange(paths: [saved], root: vault)
        XCTAssertFalse(isLookOver.withLock { isOver in isOver }, "The save took its turn between two parts.")

        let arrival = try await look.value
        XCTAssertEqual(arrival?.notes, notes, "One look reports every note, in one change.")
        XCTAssertEqual(arrival?.change, IndexRefreshChange(changedStructure: true, changedNames: true, changedRows: true))
        let notesLeft = try await index.notesInTheCloud()
        XCTAssertEqual(notesLeft, [])
    }

    /// A newer look or a closed vault ends a look between two parts. The next one does not find what was read before that.
    func testALookEndedEarlyReportsTheNotesItRead() async throws {
        let (vault, index, notes, arrivals) = try await vaultOfArrivedNotes(prefix: "EndedCloudNotesVault", partCount: 3)
        let look = Task { try await index.readNotesNowOnThisDevice(notes, root: vault) }
        await arrivals.waitUntilTheFirstPartIsRead()
        look.cancel()
        arrivals.letTheFirstPartGoOn()

        let arrival = try await look.value
        XCTAssertEqual(arrival?.notes, Array(notes.prefix(VaultIndex.maximumArrivedNotesReadAtOnce)))
        XCTAssertEqual(arrival?.change.changedRows, true)
        let notesLeft = try await index.notesInTheCloud()
        XCTAssertEqual(notesLeft, Array(notes.dropFirst(VaultIndex.maximumArrivedNotesReadAtOnce)))
    }

    /// `partCount` parts of notes, the last with one note, that were in the cloud when the index read the vault and are here now.
    private func vaultOfArrivedNotes(prefix: String, partCount: Int) async throws
        -> (vault: URL, index: VaultIndex, notes: [VaultPath], arrivals: HeldArrivals) {
        let vault = try TemporaryVault.make(prefix: prefix, for: self).root
        for number in 0...(VaultIndex.maximumArrivedNotesReadAtOnce * (partCount - 1)) {
            try Data("Text \(number) with [[Note 1]] and #topic\n".utf8).write(to: vault.appendingPathComponent("Note \(number).md"))
        }
        let arrivals = HeldArrivals()
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: arrivals.status)
        _ = try await index.reconcile(root: vault)
        let notes = try await index.notesInTheCloud()
        arrivals.bring(noteCount: notes.count)
        return (vault, index, notes, arrivals)
    }

    /// Notes that arrive all at once. The index asks about each note once in the look and once more as it reads it: the first
    /// of those is held, inside the first part, until the test lets it go on.
    private final class HeldArrivals: Sendable {
        private struct State {
            var isAway = true
            var questionsBeforeTheHold: Int?
        }
        private let state = Mutex(State())
        private let firstPartIsRead = DispatchSemaphore(value: 0), mayGoOn = DispatchSemaphore(value: 0)

        func bring(noteCount: Int) { state.withLock { state in state = State(isAway: false, questionsBeforeTheHold: noteCount) } }
        func letTheFirstPartGoOn() { mayGoOn.signal() }
        func waitUntilTheFirstPartIsRead() async {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async {
                    self.firstPartIsRead.wait()
                    continuation.resume()
                }
            }
        }

        var status: CloudFileStatus {
            CloudFileStatus(isNotDownloaded: { _ in
                let (isAway, isHeld) = self.state.withLock { state in
                    guard let questionsLeft = state.questionsBeforeTheHold else { return (state.isAway, false) }
                    state.questionsBeforeTheHold = questionsLeft == 0 ? nil : questionsLeft - 1
                    return (state.isAway, questionsLeft == 0)
                }
                if isHeld {
                    self.firstPartIsRead.signal()
                    _ = self.mayGoOn.wait(timeout: .now() + 30) // The test lets it go on; a failed one does not hang.
                }
                return isAway
            }, isDatalessPlaceholder: { _ in self.state.withLock { state in state.isAway } }, requestDownload: { _ in })
        }
    }

    /// Notes that come and go, and what the file provider was asked about them.
    private final class CountedCloud: Sendable {
        private struct State {
            var namesWithoutTheMark: Set<String> = []
            var namesOnThisDevice: Set<String> = []
            var providerQuestions: [String] = []
        }
        private let state = Mutex(State())

        var providerQuestions: [String] { state.withLock { state in state.providerQuestions } }
        func forgetQuestions() { state.withLock { state in state.providerQuestions = [] } }
        /// The file system no longer marks the note, though the provider still has it in the cloud.
        func removeMark(of name: String) { state.withLock { state in _ = state.namesWithoutTheMark.insert(name) } }
        func bring(_ name: String) { state.withLock { state in _ = state.namesOnThisDevice.insert(name) } }

        var status: CloudFileStatus {
            CloudFileStatus(isNotDownloaded: { location in
                self.state.withLock { state in
                    state.providerQuestions.append(location.lastPathComponent)
                    return !state.namesOnThisDevice.contains(location.lastPathComponent)
                }
            }, isDatalessPlaceholder: { location in
                self.state.withLock { state in
                    !state.namesOnThisDevice.contains(location.lastPathComponent) && !state.namesWithoutTheMark.contains(location.lastPathComponent)
                }
            }, requestDownload: { _ in })
        }
    }
}
