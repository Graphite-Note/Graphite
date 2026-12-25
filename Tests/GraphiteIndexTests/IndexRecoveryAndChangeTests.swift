/**
 * File: IndexRecoveryAndChangeTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A damaged index is made again, and a refresh says what it changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 25/12/2026
 */

import XCTest
import GRDB
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

/// A damaged index database must not lock a vault out, and a refresh must say whether the
/// vault-wide views have anything new to read.
@MainActor
final class IndexRecoveryAndChangeTests: XCTestCase {
    private var vault: URL!
    private var caches: URL!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "RecoveryVault", for: self).root
        caches = try TemporaryVault.make(prefix: "RecoveryCaches", for: self).root
        try Data("[[Other]] #topic".utf8).write(to: vault.appendingPathComponent("Note.md"))
        try Data("body".utf8).write(to: vault.appendingPathComponent("Other.md"))
    }

    private func databaseLocation(of vaultIdentifier: UUID) -> URL {
        caches.appendingPathComponent("Graphite/Indexes/\(vaultIdentifier.uuidString).sqlite")
    }

    private func plantFile(_ bytes: Data, at location: URL) throws {
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: location)
    }

    private func leaseAndScan(_ vaultIdentifier: UUID) async throws -> (VaultIndexLease, IndexingReport) {
        let registry = VaultIndexRegistry(cachesFolder: caches)
        let lease = try await registry.lease(forVault: vaultIdentifier, root: vault)
        var events = lease.events.makeAsyncIterator()
        lease.requestScan(.always)
        while let event = await events.next() {
            if case .scanFinished(let report, _) = event { return (lease, report) }
        }
        XCTFail("No scan ended.")
        throw CancellationError()
    }

    // MARK: A damaged database

    func testADatabaseThatIsNotADatabaseIsMadeAgainAndTheVaultOpens() async throws {
        let vaultIdentifier = UUID()
        try plantFile(Data(repeating: 0x41, count: 4096), at: databaseLocation(of: vaultIdentifier))
        try plantFile(Data("stale journal".utf8), at: URL(fileURLWithPath: databaseLocation(of: vaultIdentifier).path + "-wal"))

        let (lease, report) = try await leaseAndScan(vaultIdentifier)
        defer { lease.end() }

        XCTAssertEqual(report.discoveredFiles, 2, "The vault is read into the new index.")
        let backlinks = try await lease.index.backlinks(to: try VaultPath("Other.md"))
        XCTAssertEqual(backlinks.map(\.rawValue), ["Note.md"])
    }

    func testAHalfMigratedDatabaseIsMadeAgain() async throws {
        let vaultIdentifier = UUID()
        let location = databaseLocation(of: vaultIdentifier)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The first migration's table exists but the migration was never recorded: it fails with "table files already exists".
        let queue = try DatabaseQueue(path: location.path)
        try await queue.write { database in try database.execute(sql: "CREATE TABLE files (path TEXT)") }

        let (lease, report) = try await leaseAndScan(vaultIdentifier)
        defer { lease.end() }

        XCTAssertEqual(report.discoveredFiles, 2)
    }

    func testAnErrorOfTheMachineLeavesTheDatabaseAlone() throws {
        // A folder where the database file should be: opening fails with "unable to open", not damage.
        let location = caches.appendingPathComponent("blocked.sqlite")
        try FileManager.default.createDirectory(at: location.appendingPathComponent("inside"), withIntermediateDirectories: true)

        XCTAssertThrowsError(try VaultIndex.openRebuildingIfDamaged(databaseURL: location))

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: location.appendingPathComponent("inside").path, isDirectory: &isDirectory), "Nothing was deleted.")
    }

    /// HUNT-686: damage inside a table does not keep the database from opening, and its rows cannot be deleted one by one.
    func testRebuildingCuresAnIndexDamagedInsideATable() async throws {
        let location = caches.appendingPathComponent("damaged-inside.sqlite")
        let index = try VaultIndex(databaseURL: location)
        _ = try await index.reconcile(root: vault)
        let (rootPage, pageSize) = try await index.databasePool.read { database in
            (try Int.fetchOne(database, sql: "SELECT rootpage FROM sqlite_master WHERE name = 'files'"), try Int.fetchOne(database, sql: "PRAGMA page_size"))
        }
        // The journal is emptied into the file, or it would put the page back.
        try await index.databasePool.writeWithoutTransaction { database in _ = try database.checkpoint(.truncate) }
        try index.databasePool.close()
        let filesPage = try XCTUnwrap(rootPage), bytesPerPage = try XCTUnwrap(pageSize)
        let database = try FileHandle(forUpdating: location)
        try database.seek(toOffset: UInt64((filesPage - 1) * bytesPerPage))
        try database.write(contentsOf: Data(repeating: 0xAA, count: bytesPerPage))
        try database.close()

        let damagedIndex = try VaultIndex.openRebuildingIfDamaged(databaseURL: location)
        do {
            _ = try await damagedIndex.reconcile(root: vault)
            XCTFail("The scan read a damaged table.")
        } catch let error as DatabaseError {
            XCTAssertEqual(error.resultCode, .SQLITE_CORRUPT)
        }
        try await damagedIndex.removeAllEntries()
        let report = try await damagedIndex.reconcile(root: vault)

        XCTAssertEqual(report.updatedFiles, 2)
        let page = try await damagedIndex.search("body")
        XCTAssertEqual(page.results.map(\.path), [try VaultPath("Other.md")])
    }

    func testWhichErrorsCountAsDamage() {
        XCTAssertTrue(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: .SQLITE_NOTADB)))
        XCTAssertTrue(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: .SQLITE_CORRUPT)))
        XCTAssertFalse(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: .SQLITE_BUSY)), "Another process holds the lock for a moment.")
        XCTAssertFalse(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: .SQLITE_FULL)))
        XCTAssertFalse(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: .SQLITE_CANTOPEN)))
        XCTAssertFalse(VaultIndex.isDamagedDatabase(CocoaError(.fileWriteNoPermission)))
        // What the moment or the machine answers has a code of its own, so a large vault is not read again for it.
        for transient in [ResultCode.SQLITE_LOCKED, .SQLITE_IOERR, .SQLITE_READONLY, .SQLITE_INTERRUPT, .SQLITE_NOMEM, .SQLITE_PERM] {
            XCTAssertFalse(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: transient)), "\(transient)")
        }
        // A migration that failed on what the file holds: only a new file cures it.
        XCTAssertTrue(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: .SQLITE_ERROR)), "table already exists, no such column")
        XCTAssertTrue(VaultIndex.isDamagedDatabase(DatabaseError(resultCode: .SQLITE_CONSTRAINT)), "old rows break a new unique index")
    }

    /// A rename on a full disk showed "SQLite error 13: database or disk is full - while executing `INSERT INTO search…".
    func testAPersonIsToldOfARefusalOfTheDiskWithoutTheDatabasesWords() throws {
        for refusal in [ResultCode.SQLITE_FULL, .SQLITE_IOERR, .SQLITE_CANTOPEN, .SQLITE_READONLY] {
            let message = try XCTUnwrap(DatabaseError(resultCode: refusal, sql: "INSERT INTO search").messageOfDiskRefusal, "\(refusal)")
            XCTAssertTrue(message.contains("free space"), message)
            XCTAssertFalse(message.contains("SQL") || message.contains("INSERT"), message)
        }
        XCTAssertNil(DatabaseError(resultCode: .SQLITE_ERROR, message: "words of a search's own").messageOfDiskRefusal)
    }

    // MARK: What a refresh changed

    private func refreshedChange(after edit: (URL) throws -> Void, paths: [String]) async throws -> IndexRefreshChange {
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("index-\(UUID().uuidString).sqlite"))
        _ = try await index.reconcile(root: vault)
        try edit(vault)
        return try await index.refreshReportingChange(paths: try paths.map { path in try VaultPath(path) }, root: vault)
    }

    func testTypingInTheBodyOfANoteChangesNoStructureAndNoName() async throws {
        let change = try await refreshedChange(after: { vault in
            try Data("[[Other]] #topic and some more words typed".utf8).write(to: vault.appendingPathComponent("Note.md"))
        }, paths: ["Note.md"])

        XCTAssertEqual(change, IndexRefreshChange(changedStructure: false, changedNames: false, changedRows: true))
    }

    /// The graph, the lists of tags and properties and the map are read again when the structure changes, so a note with
    /// properties must not count as changed at each save of its text.
    func testTypingInANoteWithPropertiesChangesNoStructure() async throws {
        let properties = "---\ntitle: Week 1\ndue: 2026-01-05\ngrade: 5.5\ntopics: [math, \"[[Other]]\", { part: 2 }]\n---\n"
        let note = vault.appendingPathComponent("Note.md")
        try Data(properties.utf8).write(to: note)
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("properties.sqlite"))
        _ = try await index.reconcile(root: vault)

        for wordCount in 1...20 {
            try Data((properties + String(repeating: "word ", count: wordCount)).utf8).write(to: note)
            let change = try await index.refreshReportingChange(paths: [try VaultPath("Note.md")], root: vault)
            XCTAssertEqual(change, IndexRefreshChange(changedStructure: false, changedNames: false, changedRows: true), "\(wordCount)")
        }
    }

    /// A sync reports each file it uploads, downloads or sets an attribute of; the index holds them as they are.
    func testFilesOnlyTouchedChangeNoRow() async throws {
        let change = try await refreshedChange(after: { vault in
            for name in ["Note.md", "Other.md"] {
                let location = vault.appendingPathComponent(name).path
                XCTAssertEqual(chmod(location, 0o600), 0)
                XCTAssertEqual(setxattr(location, "com.graphite.test", "x", 1, 0, 0), 0)
            }
        }, paths: ["Note.md", "Other.md", ".obsidian/app.json"])

        XCTAssertFalse(change.changedRows)
        XCTAssertEqual(change, IndexRefreshChange(changedStructure: false, changedNames: false))
    }

    /// The first window's refresh writes the row, and the second's finds nothing left to write.
    func testWordsAnotherRefreshTookInFirstAreAChangeForEachWindowOnce() async throws {
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("shared-words.sqlite"))
        _ = try await index.reconcile(root: vault)
        let note = try VaultPath("Note.md"), start = IndexFactsVersion()
        try Data("[[Other]] #topic and more words".utf8).write(to: vault.appendingPathComponent("Note.md"))

        let first = try await index.refreshReportingChange(paths: [note], root: vault, since: start)
        let second = try await index.refreshReportingChange(paths: [note], root: vault, since: start)
        let repeated = try await index.refreshReportingChange(paths: [note], root: vault, since: second.version)

        XCTAssertEqual([first, second, repeated].map(\.change.changedRows), [true, true, false])
        XCTAssertFalse(first.change.changedStructure)
    }

    func testAnAddedLinkTagOrPropertyChangesTheStructureOnly() async throws {
        for edited in ["[[Other]] [[Third]] #topic", "[[Other]] #topic #second", "---\nkind: a\n---\n[[Other]] #topic", "[[Other]]"] {
            let change = try await refreshedChange(after: { vault in
                try Data(edited.utf8).write(to: vault.appendingPathComponent("Note.md"))
            }, paths: ["Note.md"])
            XCTAssertEqual(change, IndexRefreshChange(changedStructure: true, changedNames: false), edited)
        }
    }

    func testAnAliasChangesTheNamesAndTheStructure() async throws {
        let change = try await refreshedChange(after: { vault in
            try Data("---\naliases: [Nickname]\n---\n[[Other]] #topic".utf8).write(to: vault.appendingPathComponent("Note.md"))
        }, paths: ["Note.md"])

        XCTAssertEqual(change, IndexRefreshChange(changedStructure: true, changedNames: true))
    }

    func testANewOrRemovedFileChangesTheStructureAndTheNames() async throws {
        let created = try await refreshedChange(after: { vault in
            try Data("".utf8).write(to: vault.appendingPathComponent("Fresh.md"))
        }, paths: ["Fresh.md"])
        XCTAssertEqual(created, IndexRefreshChange(changedStructure: true, changedNames: true))

        let removed = try await refreshedChange(after: { vault in
            try FileManager.default.removeItem(at: vault.appendingPathComponent("Other.md"))
        }, paths: ["Other.md"])
        XCTAssertEqual(removed, IndexRefreshChange(changedStructure: true, changedNames: true))
    }

    /// HUNT-683: two windows on one vault share its index, and the first one's refresh left the other nothing to find.
    func testAChangeAnotherRefreshTookInFirstIsReportedToEachWindowOnce() async throws {
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("shared.sqlite"))
        _ = try await index.reconcile(root: vault)
        let note = try VaultPath("Note.md")
        let start = IndexFactsVersion()
        try Data("[[Other]] #topic #second".utf8).write(to: vault.appendingPathComponent("Note.md"))

        let first = try await index.refreshReportingChange(paths: [note], root: vault, since: start)
        let second = try await index.refreshReportingChange(paths: [note], root: vault, since: start)
        let repeated = try await index.refreshReportingChange(paths: [note], root: vault, since: second.version)

        XCTAssertEqual(first.change, IndexRefreshChange(changedStructure: true, changedNames: false))
        XCTAssertEqual(second.change, IndexRefreshChange(changedStructure: true, changedNames: false), "The other window hears of the tag too.")
        XCTAssertEqual(repeated.change, IndexRefreshChange(changedStructure: false, changedNames: false), "Once.")
    }

    func testAPlainRefreshCountsAsAChangeOnlyWhenItWritesOrRemovesRows() async throws {
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("plain.sqlite"))
        _ = try await index.reconcile(root: vault)
        let other = try VaultPath("Other.md")
        let paths = [other, try VaultPath("Missing.md"), try VaultPath(".obsidian/app.json")]

        try await index.refresh(paths: paths, root: vault)
        let unchanged = try await index.refreshReportingChange(paths: [], root: vault, since: IndexFactsVersion())
        XCTAssertEqual(unchanged.change, IndexRefreshChange(changedStructure: false, changedNames: false))

        try FileManager.default.removeItem(at: vault.appendingPathComponent("Other.md"))
        try await index.refresh(paths: paths, root: vault)
        let removed = try await index.refreshReportingChange(paths: [other], root: vault, since: unchanged.version)
        XCTAssertEqual(removed.change, IndexRefreshChange(changedStructure: true, changedNames: true))
    }

    // MARK: A note that left for the cloud

    func testANoteEvictedToTheCloudKeepsItsLinksTagsAndSearchableText() async throws {
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("evicted.sqlite"))
        let note = try VaultPath("Cloud.md")
        let modified = Date(timeIntervalSince1970: 1_700_000_000)
        try await index.update([IndexedFile(path: note, size: 30, modified: modified, markdown: "---\naliases: [Nimbus]\n---\nSee [[Target]] #weather uniqueword")], generation: "one")
        try await index.update([IndexedFile(path: try VaultPath("Target.md"), size: 1, modified: modified, markdown: "x")], generation: "one")

        // The system reports the note again after it was evicted: no text can be read now.
        try await index.update([IndexedFile(path: note, size: 30, modified: modified, created: nil, markdown: nil, isUnreadableAsText: false, isNotDownloaded: true)], generation: "two")

        let backlinks = try await index.backlinks(to: try VaultPath("Target.md"))
        XCTAssertEqual(backlinks, [note])
        let tags = try await index.tags(matching: "weather")
        XCTAssertEqual(tags.map(\.tag), ["weather"])
        let page = try await index.search("uniqueword")
        XCTAssertEqual(page.results.map(\.path), [note], "The evicted note is still found by its words.")
        let resolved = try await index.resolve("Nimbus", from: try VaultPath("Target.md"))
        XCTAssertEqual(resolved, [note], "Its alias still resolves.")
    }

    /// A tool that keeps dates, or a second change within the seconds a disk counts in.
    func testAReportedNoteWithOtherTextOfTheSameLengthAndDateIsReadAgain() async throws {
        let vault = try TemporaryVault.make(prefix: "SameDateVault", for: self).root
        let location = vault.appendingPathComponent("Note.md"), note = try VaultPath("Note.md")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        func write(_ text: String) throws {
            try Data(text.utf8).write(to: location)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: location.path)
        }
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("same-date.sqlite"))
        try write("marigold")
        try await index.refresh(paths: [note], root: vault)
        try write("snowdrop")

        try await index.refresh(paths: [note], root: vault)

        let found = try await index.search("snowdrop").results.map(\.path)
        XCTAssertEqual(found, [note])
        let hasWrittenAgain = try await index.refreshRows(paths: [note], root: vault)
        XCTAssertFalse(hasWrittenAgain, "Reported again as it is, its rows stay.")
    }

    func testANoteNeverReadAndInTheCloudStaysUnread() async throws {
        let index = try VaultIndex(databaseURL: caches.appendingPathComponent("never-read.sqlite"))
        let note = try VaultPath("Cloud.md")
        try await index.update([IndexedFile(path: note, size: 30, modified: .distantPast, created: nil, markdown: nil, isUnreadableAsText: false, isNotDownloaded: true)], generation: "one")

        let page = try await index.search("anything")
        XCTAssertTrue(page.results.isEmpty)
        let fileCount = try await index.fileCount()
        XCTAssertEqual(fileCount, 1, "The note is in the inventory.")
    }
}
