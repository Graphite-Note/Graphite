/**
 * File: SentNotesRecordTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The record of what went into the system's index: only changed notes are sent, gone and excluded ones are
 *              deleted, nothing is taken for deleted before a scan ends, and a lost record starts over.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteIndex

final class SentNotesRecordTests: XCTestCase {
    /// Stands for the system's index: does what the record says and notes it down, as a sender does.
    private final class SystemIndex {
        private(set) var paths: Set<String> = []
        private(set) var steps: [String] = []

        func bringUpToDate(_ changes: SentNotesChanges, in record: SentNotesRecord) async throws {
            steps = []
            if changes.deletesEverythingFirst {
                paths = []
                steps.append("delete everything")
                try await record.everythingWasDeleted()
            }
            try await record.notesWillBeSent(changes.notesToSend)
            for note in changes.notesToSend {
                paths.insert(note.path)
                steps.append("send " + note.path)
            }
            try await record.notesWereSent(changes.notesToSend)
            for path in changes.pathsToDelete {
                paths.remove(path)
                steps.append("delete " + path)
            }
            try await record.notesWereDeleted(changes.pathsToDelete)
        }
    }

    private struct Setting {
        let vault: TemporaryVault
        let index: VaultIndex
        let recordLocation: URL
        let systemIndex = SystemIndex()

        func openRecord(textVersion: Int = 1) throws -> SentNotesRecord { try SentNotesRecord(databaseURL: recordLocation, textVersion: textVersion) }

        /// Scans, does what the record says, and returns the steps.
        func update(_ record: SentNotesRecord, besides exclusions: NoteExclusions = NoteExclusions()) async throws -> [String] {
            _ = try await index.reconcile(root: vault.root)
            guard let changes = try await record.changes(in: index, besides: exclusions) else { return ["nothing known"] }
            try await systemIndex.bringUpToDate(changes, in: record)
            return systemIndex.steps
        }
    }

    private func makeSetting(_ files: [String: String]) throws -> Setting {
        let vault = try TemporaryVault.make(prefix: "SentNotesVault", files: files, for: self)
        let index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"))
        return Setting(vault: vault, index: index, recordLocation: vault.cacheDirectory.appendingPathComponent("record/sent.sqlite"))
    }

    func testOnlyChangedNotesAreSentAndGoneOnesDeleted() async throws {
        let setting = try makeSetting(["a.md": "a", "Folder/b.markdown": "b", "picture.txt": "no note"])
        let record = try setting.openRecord()
        let firstRun = try await setting.update(record)
        XCTAssertEqual(firstRun, ["delete everything", "send Folder/b.markdown", "send a.md"])
        let unchangedRun = try await setting.update(record)
        XCTAssertEqual(unchangedRun, [])

        try setting.vault.writeFile("a.md", text: "a changed")
        try FileManager.default.moveItem(at: setting.vault.location(of: "Folder/b.markdown"), to: setting.vault.location(of: "Folder/c.markdown"))
        let nextRun = try await setting.update(try setting.openRecord())
        XCTAssertEqual(nextRun, ["send Folder/c.markdown", "send a.md", "delete Folder/b.markdown"], "A renamed note is there under its new name before the old one goes.")
        try FileManager.default.removeItem(at: setting.vault.location(of: "a.md"))
        let lastRun = try await setting.update(record)
        XCTAssertEqual(lastRun, ["delete a.md"])
        XCTAssertEqual(setting.systemIndex.paths, ["Folder/c.markdown"])
    }

    func testRebuildingTheIndexDeletesNothing() async throws {
        let setting = try makeSetting(["a.md": "a"])
        let record = try setting.openRecord()
        let beforeAnyScan = try await record.changes(in: setting.index, besides: NoteExclusions())
        XCTAssertNil(beforeAnyScan)
        _ = try await setting.update(record)
        try await setting.index.removeAllEntries()
        let whileEmpty = try await record.changes(in: setting.index, besides: NoteExclusions())
        XCTAssertNil(whileEmpty)
        let afterTheScan = try await setting.update(record)
        XCTAssertEqual(afterTheScan, [])
    }

    func testALostOrDamagedRecordStartsOver() async throws {
        let setting = try makeSetting(["a.md": "a"])
        _ = try await setting.update(try setting.openRecord())
        try Data("not a database, but long enough to be taken for a damaged one".utf8).write(to: setting.recordLocation)
        let afterDamage = try await setting.update(try setting.openRecord())
        XCTAssertEqual(afterDamage, ["delete everything", "send a.md"])
        try FileManager.default.removeItem(at: setting.recordLocation)
        let lost = try setting.openRecord()
        let firstLook = try await lost.changes(in: setting.index, besides: NoteExclusions())
        XCTAssertEqual(firstLook?.deletesEverythingFirst, true)
        let secondLook = try await lost.changes(in: setting.index, besides: NoteExclusions())
        XCTAssertEqual(secondLook, firstLook, "Until everything was deleted, the record says so again.")
        XCTAssertEqual(try setting.recordLocation.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
    }

    /// The app can end between the system taking a batch and the record knowing it. The note must not stay there for good.
    func testANoteSentJustBeforeTheAppEndedIsSentAgainOrDeleted() async throws {
        let setting = try makeSetting(["a.md": "a", "b.md": "b"])
        let record = try setting.openRecord()
        try await record.everythingWasDeleted()
        _ = try await setting.index.reconcile(root: setting.vault.root)
        let changes = try await record.changes(in: setting.index, besides: NoteExclusions())
        try await record.notesWillBeSent(try XCTUnwrap(changes).notesToSend)

        try FileManager.default.removeItem(at: setting.vault.location(of: "b.md"))
        let nextRun = try await setting.update(try setting.openRecord())
        XCTAssertEqual(nextRun, ["send a.md", "delete b.md"])
    }

    func testAChangeInHowNotesAreReadSendsThemAgain() async throws {
        let setting = try makeSetting(["a.md": "a"])
        _ = try await setting.update(try setting.openRecord(textVersion: 1))
        let laterVersion = try await setting.update(try setting.openRecord(textVersion: 2))
        XCTAssertEqual(laterVersion, ["send a.md"])
    }

    func testExcludedNotesAreNeverSentAndGoAsSoonAsTheyAreExcluded() async throws {
        let setting = try makeSetting([
            "open.md": "![[Private/secret]] ![[tagged]]", "Private/secret.md": "s", "tagged.md": "Text #diary/dreams",
            "listed.md": "---\ntags: [diary]\n---\n", "status.md": "---\nStatus: [ok, Draft]\n---\n", "nested.md": "---\nstatus: done\n---\n", "alone.md": "x",
        ])
        let record = try setting.openRecord()
        let exclusions = NoteExclusions(folders: [try VaultPath("Private")], files: [try VaultPath("alone.md")], tags: ["Diary"],
                                        properties: [.init(name: "status", value: "draft")])
        let firstRun = try await setting.update(record, besides: exclusions)
        XCTAssertEqual(firstRun, ["delete everything", "send nested.md", "send open.md"])
        let runWithOneMore = try await setting.update(record, besides: NoteExclusions(folders: [.root]))
        XCTAssertEqual(runWithOneMore, ["delete nested.md", "delete open.md"])
        let runWithNone = try await setting.update(record)
        XCTAssertEqual(runWithNone.count, 7)

        // The index and a reader with only the file agree.
        let allowedPaths = try await setting.index.completeNoteRevisions(besides: exclusions)
        for path in setting.systemIndex.paths {
            let isExcluded = exclusions.excludesNote(at: try VaultPath(path), markdown: try setting.vault.readText(at: path))
            XCTAssertEqual(isExcluded, allowedPaths?[path] == nil, path)
        }
    }

    /// A note still in the cloud, or too large to read, may hold the tag that keeps it out.
    func testANoteTheIndexCouldNotReadIsLeftOutWhenItsTextDecides() async throws {
        let vault = try TemporaryVault.make(prefix: "SentNotesVault", files: ["away.md": "#diary"], for: self)
        let status = CloudFileStatus(isNotDownloaded: { _ in true }, isDatalessPlaceholder: { _ in true }, requestDownload: { _ in })
        let index = try VaultIndex(databaseURL: vault.cacheDirectory.appendingPathComponent("index.sqlite"), cloudFileStatus: status)
        _ = try await index.reconcile(root: vault.root)
        let byTag = try await index.completeNoteRevisions(besides: NoteExclusions(tags: ["diary"]))
        XCTAssertEqual(byTag, [:])
        let byFolder = try await index.completeNoteRevisions(besides: NoteExclusions(folders: [try VaultPath("Other")]))
        XCTAssertEqual(byFolder?.count, 1)
    }

    func testARecordIsKeptPerVaultOutsideCaches() {
        let folders = ApplicationFolders.temporary(below: URL(fileURLWithPath: "/tmp/device"))
        let vault = UUID()
        XCTAssertEqual(SentNotesRecord.location(ofVault: vault, in: folders).path, "/tmp/device/Application Support/System Index Records/\(vault.uuidString).sqlite")
    }

    // MARK: `.markdown` files (`VaultNoteCopies.swift`)

    func testCopiesOfAVaultCoverMarkdownFilesOfBothExtensions() async throws {
        let setting = try makeSetting(["a.md": "[[b]]", "b.markdown": "---\nup: \"[[a]]\"\n---\n[[a]]", "c.MARKDOWN": "", "d.txt": ""])
        _ = try await setting.index.reconcile(root: setting.vault.root)
        let revisions = try await setting.index.noteRevisions()
        XCTAssertEqual(Set(revisions.keys), ["a.md", "b.markdown", "c.MARKDOWN"])
        let links = try await setting.index.resolvedLinks()
        XCTAssertEqual(links["b.markdown"]?.map(\.isInProperties), [false, true])
        let someLinks = try await setting.index.resolvedLinks(ofNotesAt: ["b.markdown"])
        XCTAssertEqual(someLinks["b.markdown"], links["b.markdown"])
    }
}
