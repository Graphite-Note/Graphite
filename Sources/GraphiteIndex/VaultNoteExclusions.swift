/**
 * File: VaultNoteExclusions.swift
 * -------------------------------
 * Layer: Index
 * Description: Which notes of a vault may go into the system's index, with their revisions: all but those a folder, a
 *              file, a tag or a property keeps out.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// `noteRevisions()` without the notes that `exclusions` keep out; nil until a scan of the whole vault has finished,
    /// since before that a missing note may only not have been read yet (as after Rebuild Index).
    ///
    /// A note the index could not read is left out when tags or properties decide, which are in its text.
    public func completeNoteRevisions(besides exclusions: NoteExclusions) throws -> [String: String]? {
        try readThroughTheWriter { database in
            guard try Self.hasFinishedScanFact(in: database) else { return nil }
            var revisions = try Self.noteRevisions(in: database)
            for path in Array(revisions.keys) {
                let vaultPath = try? VaultPath(path) // A stored path that is not valid names no file that could be sent.
                if vaultPath.map(exclusions.excludesFile(at:)) ?? true { revisions[path] = nil }
            }
            guard exclusions.dependOnContents else { return revisions }
            for path in try Self.notePathsKeptOutByContents(exclusions, in: database) { revisions[path] = nil }
            return revisions
        }
    }

    private static func notePathsKeptOutByContents(_ exclusions: NoteExclusions, in database: Database) throws -> Set<String> {
        var paths = try Set(String.fetchAll(database, sql: "SELECT path FROM files WHERE contentIndexed != ? AND \(markdownCondition(on: "path"))",
                                            arguments: [IndexedContentState.indexed.rawValue]))
        for tag in try String.fetchAll(database, sql: "SELECT DISTINCT tag FROM tags") where exclusions.excludesNotes(tagged: tag) {
            paths.formUnion(try String.fetchAll(database, sql: "SELECT path FROM tags WHERE tag = ?", arguments: [tag]))
        }
        let decoder = JSONDecoder()
        for key in try String.fetchAll(database, sql: "SELECT DISTINCT key FROM properties") where exclusions.namesProperty(key) {
            for row in try Row.fetchAll(database, sql: "SELECT path, node FROM properties WHERE key = ?", arguments: [key]) {
                let encodedNode: String = row["node"]
                // A value that cannot be read could be the one that keeps the note out.
                let node = decodedScalarNode(encodedNode) ?? (try? decoder.decode(BaseFrontmatterNode.self, from: Data(encodedNode.utf8))) // Kept out below.
                let isKeptOut = node.map { node in exclusions.excludesNotes(with: BaseFrontmatterEntry(key: key, node: node)) } ?? true
                if isKeptOut { paths.insert(row["path"]) }
            }
        }
        return paths
    }
}
