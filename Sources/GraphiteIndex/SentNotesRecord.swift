/**
 * File: SentNotesRecord.swift
 * ---------------------------
 * Layer: Index
 * Description: Which notes of a vault were sent to the system's index, and in which revision, so only changed notes are
 *              sent again and notes that are gone or kept out are deleted there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// What brings the system's index up to date with a vault (`SentNotesRecord.changes(in:besides:)`), in the order to do it.
/// A renamed note is one of each: its new item is sent before the old one is deleted, so an answer never misses it.
public struct SentNotesChanges: Equatable, Sendable {
    public struct Note: Equatable, Sendable {
        public let path: String
        /// What `SentNotesRecord.notesWereSent` keeps once the note is sent.
        public let revision: String
    }

    /// Nothing is known of what was sent before: every item of the vault is deleted first.
    public let deletesEverythingFirst: Bool
    /// By path, so a run that is cut short goes on where it stopped.
    public let notesToSend: [Note]
    public let pathsToDelete: [String]

    public var isEmpty: Bool { !deletesEverythingFirst && notesToSend.isEmpty && pathsToDelete.isEmpty }
}

/// What was sent of one vault, in a database of its own beside the vault's settings on this device. It is no cache: were
/// it lost with nobody noticing, items of deleted notes would stay in the system's index. So a record that is new, was
/// lost or cannot be read says that everything has to be deleted and sent again.
///
/// It is kept out of backups: a device set up from one has an empty system index, and its record has to be new too.
public actor SentNotesRecord {
    private static let everythingDeletedFact = "everythingWasDeleted"

    private let databaseQueue: DatabaseQueue
    private let textVersion: Int

    /// - Parameter textVersion: Goes up when notes are turned into text differently, which sends all of them again.
    public init(databaseURL: URL, textVersion: Int) throws {
        self.textVersion = textVersion
        try FileManager.default.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            databaseQueue = try Self.openedDatabase(at: databaseURL)
        } catch let error where VaultIndex.isDamagedDatabase(error) {
            for suffix in ["", "-journal", "-wal", "-shm"] where FileManager.default.fileExists(atPath: databaseURL.path + suffix) {
                try FileManager.default.removeItem(atPath: databaseURL.path + suffix)
            }
            databaseQueue = try Self.openedDatabase(at: databaseURL)
        }
        var location = databaseURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try location.setResourceValues(values)
    }

    /// The record of a vault, in the Application Support folder: the system may empty Caches at any time.
    public static func location(ofVault vaultIdentifier: UUID, in folders: ApplicationFolders) -> URL {
        (folders.applicationSupportFolder ?? URL.applicationSupportDirectory)
            .appendingPathComponent("System Index Records", isDirectory: true).appendingPathComponent(vaultIdentifier.uuidString + ".sqlite")
    }

    private static func openedDatabase(at location: URL) throws -> DatabaseQueue {
        let databaseQueue = try DatabaseQueue(path: location.path)
        var migrator = DatabaseMigrator()
        migrator.registerMigration("sent-notes-1") { database in
            try database.execute(sql: """
                CREATE TABLE sent_notes (path TEXT PRIMARY KEY NOT NULL, revision TEXT) WITHOUT ROWID;
                CREATE TABLE facts (name TEXT PRIMARY KEY NOT NULL) WITHOUT ROWID;
                """)
        }
        try migrator.migrate(databaseQueue)
        return databaseQueue
    }

    // MARK: What to do

    /// What brings the system's index up to date with the vault, or nil while `index` has not finished a scan: notes it
    /// has not read yet would be taken for deleted ones.
    public func changes(in index: VaultIndex, besides exclusions: NoteExclusions) async throws -> SentNotesChanges? {
        guard let revisions = try await index.completeNoteRevisions(besides: exclusions) else { return nil }
        return try changes(toReach: revisions)
    }

    /// `changes(in:besides:)` for the revision of every note that may be sent, by path.
    func changes(toReach revisions: [String: String]) throws -> SentNotesChanges {
        let (isKnown, sentRevisions) = try databaseQueue.read { database in
            (try Bool.fetchOne(database, sql: "SELECT 1 FROM facts WHERE name = ?", arguments: [Self.everythingDeletedFact]) ?? false,
             try Row.fetchAll(database, sql: "SELECT path, revision FROM sent_notes").reduce(into: [String: String?]()) { sentRevisions, row in
                 sentRevisions.updateValue(row["revision"] as String?, forKey: row["path"])
             })
        }
        let notesToSend = revisions.map { path, revision in SentNotesChanges.Note(path: path, revision: "\(textVersion)|\(revision)") }
            .filter { note in !isKnown || sentRevisions[note.path] != .some(note.revision) }
            .sorted { firstNote, secondNote in firstNote.path < secondNote.path }
        let pathsToDelete = isKnown ? sentRevisions.keys.filter { path in revisions[path] == nil }.sorted() : []
        return SentNotesChanges(deletesEverythingFirst: !isKnown, notesToSend: notesToSend, pathsToDelete: pathsToDelete)
    }

    // MARK: What was done

    /// Call it before a batch goes to the system's index. The notes are then known to be there, in no revision, so they
    /// are sent again or deleted if the app ends before `notesWereSent`.
    public func notesWillBeSent(_ notes: [SentNotesChanges.Note]) throws {
        try record(notes.map { note in (note.path, nil) })
    }

    /// Call it once the system's index accepted the batch, and never before.
    public func notesWereSent(_ notes: [SentNotesChanges.Note]) throws {
        try record(notes.map { note in (note.path, note.revision) })
    }

    private func record(_ revisions: [(path: String, revision: String?)]) throws {
        try databaseQueue.write { database in
            let insertion = try database.cachedStatement(sql: "INSERT OR REPLACE INTO sent_notes (path, revision) VALUES (?, ?)")
            for (path, revision) in revisions { try insertion.execute(arguments: [path, revision]) }
        }
    }

    /// Call it once the system's index deleted the items. Until then they are among `pathsToDelete` again, so a deletion
    /// that fails is tried again.
    public func notesWereDeleted(_ paths: [String]) throws {
        try databaseQueue.write { database in
            for path in paths { try database.execute(sql: "DELETE FROM sent_notes WHERE path = ?", arguments: [path]) }
        }
    }

    /// Call it once the system's index deleted every item of the vault: the record is known to be true from now on.
    public func everythingWasDeleted() throws {
        try databaseQueue.write { database in
            try database.execute(sql: "DELETE FROM sent_notes")
            try database.execute(sql: "INSERT OR IGNORE INTO facts (name) VALUES (?)", arguments: [Self.everythingDeletedFact])
        }
    }
}
