/**
 * File: VaultRememberedBases.swift
 * --------------------------------
 * Layer: Index
 * Description: The text of each `.base` file as it was last on this device, so that a base whose file iCloud took off the
 *              device, and is slow to bring back, is still shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Not among `perFileTables`, whose rows go each time their file is written: these are kept while the file is in the cloud.
    static let rememberedBasesTable = "remembered_bases"

    static func registerRememberedBasesMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("remembered-bases-27") { database in
            try database.execute(sql: """
                CREATE TABLE \(rememberedBasesTable) (path TEXT PRIMARY KEY NOT NULL, size INTEGER NOT NULL, modified REAL NOT NULL, text TEXT NOT NULL)
                """)
        }
    }

    /// The size and the date a file is told apart by, which a file in the cloud has too.
    private struct FileStamp: Equatable {
        let size: Int
        let modified: Double

        init?(of location: URL) {
            var location = location
            location.removeAllCachedResourceValues()
            guard let values = try? location.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), // Not there: no stamp.
                  let size = values.fileSize, let modified = values.contentModificationDate else { return nil }
            self.size = size
            self.modified = modified.timeIntervalSince1970
        }

        init(size: Int, modified: Double) {
            self.size = size
            self.modified = modified
        }
    }

    /// What the base at `path` said when it was last read here; nil when it never was.
    public nonisolated func rememberedBase(at path: VaultPath, root: URL) async throws -> RememberedBase? {
        let remembered = try await readOnAReader { database -> (text: String, stamp: FileStamp)? in
            try Row.fetchOne(database, sql: "SELECT size, modified, text FROM \(Self.rememberedBasesTable) WHERE path = ?", arguments: [path.rawValue])
                .map { row in (row["text"], FileStamp(size: row["size"], modified: row["modified"])) }
        }
        guard let remembered else { return nil }
        return RememberedBase(text: remembered.text, isCurrent: try FileStamp(of: path.url(in: root)) == remembered.stamp)
    }

    /// Reads the bases on this device that changed since they were last remembered, and forgets those no longer in the
    /// vault. A base in the cloud keeps what is remembered of it, and is not asked for.
    public nonisolated func rememberBasesOnThisDevice(root: URL) async throws {
        let (changedPaths, hasForgettable) = try await readOnAReader { database in
            let changedPaths = try String.fetchAll(database, sql: """
                SELECT files.path FROM files LEFT JOIN \(Self.rememberedBasesTable) AS remembered ON remembered.path = files.path
                WHERE files.path LIKE '%.base' AND files.size BETWEEN 0 AND ?
                  AND (remembered.path IS NULL OR remembered.size <> files.size OR remembered.modified <> files.modified)
                ORDER BY files.path LIMIT ?
                """, arguments: [BaseDefinition.maximumSourceBytes, Self.maximumCloudBasesPerPass])
            return (changedPaths, try Bool.fetchOne(database, sql: "SELECT EXISTS (\(Self.forgettableBases))") ?? false)
        }
        let located = changedPaths.compactMap { path -> (path: String, location: URL, stamp: FileStamp)? in
            guard let location = try? VaultPath(path).url(in: root), // Outside the vault: not the vault's base.
                  !cloudFileStatus.isDatalessPlaceholder(location), let stamp = FileStamp(of: location) else { return nil }
            return (path, location, stamp)
        }
        guard !located.isEmpty || hasForgettable else { return }
        let readings = await Self.readNotes(at: located.map(\.location), drawingRecordings: .none)
        let read = zip(located, readings).compactMap { base, reading -> (path: String, stamp: FileStamp, text: String)? in
            // One saved while it was read is left to the next pass: its text and its stamp may not belong together.
            guard case .text(let text) = reading, FileStamp(of: base.location) == base.stamp else { return nil }
            return (base.path, base.stamp, text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        }
        try await databasePool.write { database in
            try database.execute(sql: "DELETE FROM \(Self.rememberedBasesTable) WHERE path IN (\(Self.forgettableBases))")
            for base in read {
                try database.execute(sql: "INSERT OR REPLACE INTO \(Self.rememberedBasesTable) (path, size, modified, text) VALUES (?, ?, ?, ?)",
                                     arguments: [base.path, base.stamp.size, base.stamp.modified, base.text])
            }
        }
    }

    private static let forgettableBases = "SELECT path FROM \(rememberedBasesTable) WHERE path NOT IN (SELECT path FROM files)"
}
