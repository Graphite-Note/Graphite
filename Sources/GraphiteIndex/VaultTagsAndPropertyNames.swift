/**
 * File: VaultTagsAndPropertyNames.swift
 * -------------------------------------
 * Layer: Index
 * Description: The vault's nested tags and its property names, each with the number of notes that have it.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// A property name used in the vault, how many notes use it, and a few of its values, from
/// which its type is inferred when `types.json` does not assign one.
public struct PropertyUsage: Sendable {
    public let key: String
    public let fileCount: Int
    public let sampleValues: [BaseFrontmatterNode]
}

/// One way the vault writes a tag or a property's name.
struct NameSpelling {
    let name: String
    let fileCount: Int
    let firstPath: String

    /// The ways the vault writes the tag, spellings that differ in ASCII capitals.
    static func spellings(ofTag tag: String, in database: Database) throws -> [NameSpelling] {
        try spellings(of: tag, counted: "SELECT tag, COUNT(DISTINCT path), MIN(path) FROM tags WHERE tag = ? COLLATE NOCASE GROUP BY tag", in: database)
    }

    /// The ways the vault writes the property's name, spellings that differ in ASCII capitals. A note has a spelling once.
    static func spellings(ofProperty key: String, in database: Database) throws -> [NameSpelling] {
        try spellings(of: key, counted: "SELECT key, COUNT(*), MIN(path) FROM properties WHERE key = ? COLLATE NOCASE GROUP BY key", in: database)
    }

    private static func spellings(of name: String, counted statement: String, in database: Database) throws -> [NameSpelling] {
        try Row.fetchAll(database.cachedStatement(sql: statement), arguments: [name]).map { row in
            NameSpelling(name: row[0], fileCount: row[1], firstPath: row[2])
        }
    }

    /// The spelling most notes have; of two in as many notes, the first note's by path.
    func isPreferred(to other: NameSpelling) -> Bool {
        if fileCount != other.fileCount { return fileCount > other.fileCount }
        if firstPath != other.firstPath { return firstPath < other.firstPath }
        return name < other.name
    }
}

extension VaultIndex {
    static func registerPropertiesByNoteAndNameMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("properties-by-note-and-name-19") { database in
            // A base reads every property of its notes, and a filter, the notes' icons and the property list read
            // one name's notes and values. The table is sorted by note and the index holds a name's values, so
            // neither looks its rows up one by one.
            try database.execute(sql: """
                CREATE TABLE properties_by_note (
                  path TEXT NOT NULL, position INTEGER NOT NULL, key TEXT NOT NULL, node TEXT NOT NULL,
                  PRIMARY KEY (path, position)
                ) WITHOUT ROWID;
                INSERT OR IGNORE INTO properties_by_note SELECT path, position, key, node FROM properties ORDER BY path, position;
                DROP TABLE properties;
                ALTER TABLE properties_by_note RENAME TO properties;
                CREATE INDEX properties_key_path_node ON properties(key COLLATE NOCASE, path, node);
                """)
        }
    }

    /// Every level of every tag (`course` and `course/math` for `#course/math`), each with
    /// the notes that have it or a tag nested under it, for the Tags view's nested list.
    public nonisolated func nestedTagCounts() async throws -> [TagCount] {
        try await readOnAReader { database in
            // Tags that differ only in capitals, in any language, are one tag and count their notes once.
            try Self.noteCounts(ofNamesIn: "SELECT tag, path FROM tags ORDER BY path", in: database) { tag in
                Self.levels(ofTag: tag).map { level in (Self.foldedKey(level), level) }
            }.map { name in TagCount(tag: name.spelling, fileCount: name.noteCount) }
        }
    }

    /// Every property name in the vault, names differing only in capitals, in any language, counted once, as
    /// Obsidian counts them, and written as most notes write them; of two spellings in as many notes, as the first note by path.
    public nonisolated func propertyUsages(sampleCount: Int = 5) async throws -> [PropertyUsage] {
        try await readOnAReader { database in
            // The names' index holds a name's rows sorted by note, so SQLite counts them without reading the table. A note
            // has a spelling once, as YAML asks: only a name the vault writes in several ways needs its notes told apart.
            let names = try Row.fetchAll(database, sql: """
                SELECT MIN(key), MAX(key), COUNT(*) FROM properties GROUP BY key COLLATE NOCASE ORDER BY key COLLATE NOCASE
                """)
            // A few rows of each name through the same index; ranking every property of the vault took as long as counting them.
            let samples = try database.cachedStatement(sql: "SELECT path, node FROM properties WHERE key = ? COLLATE NOCASE ORDER BY path LIMIT ?")
            let noteCount = try database.cachedStatement(sql: "SELECT COUNT(DISTINCT path) FROM properties WHERE key = ? COLLATE NOCASE")
            let decoder = JSONDecoder()
            // SQLite groups spellings that differ in ASCII capitals; `Étude` and `étude` are grouped here.
            var foldedKeys: [String] = []
            var namesByKey: [String: [(key: String, fileCount: Int)]] = [:]
            var spellingsByKey: [String: [NameSpelling]] = [:]
            var samplesByKey: [String: [BaseFrontmatterNode]] = [:]
            for name in names {
                let key: String = name[0], greatestSpelling: String = name[1], rowCount: Int = name[2]
                let rows = try Row.fetchAll(samples, arguments: [key, max(sampleCount, 1)])
                let foldedKey = key.lowercased()
                if namesByKey[foldedKey] == nil { foldedKeys.append(foldedKey) }
                // Compared by their bytes, as SQLite does: `é` in one character or in two is equal in Swift.
                if key.utf8.elementsEqual(greatestSpelling.utf8) {
                    spellingsByKey[foldedKey, default: []].append(NameSpelling(name: key, fileCount: rowCount, firstPath: rows.first?[0] ?? ""))
                    namesByKey[foldedKey, default: []].append((key, rowCount))
                } else {
                    namesByKey[foldedKey, default: []].append((key, try Int.fetchOne(noteCount, arguments: [key]) ?? rowCount))
                    spellingsByKey[foldedKey, default: []] += try NameSpelling.spellings(ofProperty: key, in: database)
                }
                for row in rows.prefix(sampleCount) {
                    let encodedNode: String = row[1]
                    guard let node = try? decoder.decode(BaseFrontmatterNode.self, from: Data(encodedNode.utf8)) else { continue } // Unreadable: no sample.
                    samplesByKey[foldedKey, default: []].append(node)
                }
            }
            return try foldedKeys.compactMap { foldedKey in
                let names = namesByKey[foldedKey] ?? []
                guard let mostUsed = spellingsByKey[foldedKey]?.min(by: { left, right in left.isPreferred(to: right) }) else { return nil }
                // One note may use several spellings, so their counts cannot be added.
                let fileCount = names.count == 1 ? names[0].fileCount
                    : try Self.paths(withPropertyKeysSpelled: names.map(\.key), in: database).count
                return PropertyUsage(key: mostUsed.name, fileCount: fileCount, sampleValues: Array((samplesByKey[foldedKey] ?? []).prefix(sampleCount)))
            }
        }
    }

    /// The tags a nested tag counts for: the text before each "/", and the whole tag.
    static func levels(ofTag tag: String) -> [String] {
        let scalars = tag.unicodeScalars
        var levels = scalars.indices.filter { position in scalars[position] == "/" }.map { separator in String(scalars[..<separator]) }
        if scalars.last != "/" { levels.append(tag) }
        return levels.filter { level in !level.isEmpty }
    }

    /// One name, in the first of its spellings by its bytes, and how many notes have it in any of them.
    private struct NameCount {
        let key: String
        var spelling: String
        var noteCount = 0
        /// The last note counted, so a note that has the name twice counts once.
        var lastNoteNumber = 0
    }

    /// How many notes have each name, sorted by the names' keys. Counted here in one pass: SQLite's own count of
    /// distinct notes keeps every pair of a name and a path in a sorted table, and took a tenth of a second for 32,000 notes.
    /// - Parameters:
    ///   - sql: Reads a written text and its note's path, sorted by path.
    ///   - names: The names a written text counts for, each with the key its spellings share. Asked once for each text.
    private static func noteCounts(ofNamesIn sql: String, in database: Database,
                                   names: (String) -> [(key: String, spelling: String)]) throws -> [NameCount] {
        var counts: [NameCount] = []
        var positionsByKey: [String: Int] = [:]
        var positionsByText: [String: [Int]] = [:]
        var notePath = "", noteNumber = 0
        let rows = try Row.fetchCursor(database, sql: sql)
        while let row = try rows.next() {
            let text: String = row[0], path: String = row[1]
            if path != notePath || noteNumber == 0 {
                notePath = path
                noteNumber += 1
            }
            let positions = positionsByText[text] ?? names(text).map { name in
                let position = positionsByKey[name.key] ?? counts.count
                if position == counts.count {
                    positionsByKey[name.key] = position
                    counts.append(NameCount(key: name.key, spelling: name.spelling))
                } else if name.spelling.utf8.lexicographicallyPrecedes(counts[position].spelling.utf8) {
                    counts[position].spelling = name.spelling
                }
                return position
            }
            positionsByText[text] = positions
            for position in positions where counts[position].lastNoteNumber != noteNumber {
                counts[position].lastNoteNumber = noteNumber
                counts[position].noteCount += 1
            }
        }
        return counts.sorted { leftName, rightName in leftName.key.utf8.lexicographicallyPrecedes(rightName.key.utf8) }
    }
}
