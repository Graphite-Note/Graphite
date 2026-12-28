/**
 * File: VaultCloudNotesTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Notes the index found in the cloud are asked for and read once they arrive, so a base's property filter
 *              finds them without the note being opened (Docs/Bases-speed-todo.md section 1).
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 27/12/2026
 */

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

    /// A copy of the vault, such as the PostgreSQL Mirror, holds each of its notes, and `.markdown` is a note's extension too.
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
}
