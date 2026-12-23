/**
 * File: PropertyValueQueries.swift
 * --------------------------------
 * Layer: Index
 * Description: The values one property takes across the vault, with how many notes use each, for suggestions while a
 *              value is typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// A value a property takes in the vault, and how many notes give it that value.
public struct PropertyValueCount: Hashable, Sendable {
    public let value: String
    public let fileCount: Int
    /// Whether most notes write it in quotes, as text: `"1.10"`, which without them is the number 1.1.
    public var isText = false
}

extension VaultIndex {
    /// At most this many of a property's rows are read for its values, first notes by path first, which bounds the time in
    /// a vault of any size. Well above a large vault's notes: a lower number left out the values of its last folders.
    static let maximumPropertyRowsReadForValues = 200_000

    /// The values the property named `key` (in any capitals) takes, each item of a list counted as a value, that contain
    /// `query` ignoring capitals and accents; most used first, then alphabetically, at most `limit`. Spellings that
    /// differ only in capitals are one value, written as most notes write it.
    public nonisolated func propertyValues(of key: String, matching query: String, limit: Int = 40) async throws -> [PropertyValueCount] {
        guard limit > 0 else { return [] }
        return try await readOnAReader { database in
            let spellings = try Self.spellings(ofPropertyKey: key, in: database)
            let sql = """
                SELECT path, node FROM properties WHERE key COLLATE NOCASE IN (\(databaseQuestionMarks(count: spellings.count))) ORDER BY path LIMIT ?
                """
            let rows = try Row.fetchCursor(database, sql: sql,
                                           arguments: StatementArguments(spellings) + StatementArguments([Self.maximumPropertyRowsReadForValues]))
            return try Self.valueCounts(of: rows, matching: query, limit: limit)
        }
    }

    /// At most this many of a property's values are kept for suggestions read once and filtered as the person types.
    public static let maximumPropertyValuesKeptForSuggestions = 2_000

    /// The values of `counts` (read with an empty query, most used first) that contain `query` ignoring capitals and
    /// accents, in the same order, at most `limit`: what `propertyValues(of:matching:limit:)` answers for `query`, without
    /// reading the index again at each keystroke.
    public nonisolated static func propertyValues(_ counts: [PropertyValueCount], matching query: String, limit: Int) -> [PropertyValueCount] {
        guard !query.isEmpty else { return Array(counts.prefix(limit)) }
        return Array(counts.lazy.filter { count in contains(count.value, query) }.prefix(limit))
    }

    /// A value in all its spellings: how many rows write each, and how many notes have it.
    private struct ValueUse {
        var countsBySpelling: [String: Int] = [:]
        /// How many of a spelling's rows write it in quotes.
        var quotedCountsBySpelling: [String: Int] = [:]
        var noteCount = 0
        /// The last note counted, so a note that has the value twice counts once.
        var lastNoteNumber = 0

        /// The value in the spelling most rows write; `folded` for a value with none.
        func count(ofValue folded: String) -> PropertyValueCount {
            let mostWritten = countsBySpelling.max { left, right in left.value != right.value ? left.value < right.value : left.key > right.key }
            guard let mostWritten else { return PropertyValueCount(value: folded, fileCount: noteCount) }
            return PropertyValueCount(value: mostWritten.key, fileCount: noteCount,
                                      isText: quotedCountsBySpelling[mostWritten.key, default: 0] * 2 > mostWritten.value)
        }
    }

    /// Counts the values of rows sorted by path, as `propertyValues(of:matching:limit:)` describes. Most notes repeat a
    /// value another note has, so each written node is decoded once.
    private nonisolated static func valueCounts(of rows: RowCursor, matching query: String, limit: Int) throws -> [PropertyValueCount] {
        let decoder = JSONDecoder()
        var valuesByNode: [String: [(folded: String, spelling: String, isQuoted: Bool)]] = [:]
        var usesByValue: [String: ValueUse] = [:]
        var notePath = "", noteNumber = 0
        while let row = try rows.next() {
            let path: String = row[0], encodedNode: String = row[1]
            if path != notePath || noteNumber == 0 {
                notePath = path
                noteNumber += 1
            }
            let values: [(folded: String, spelling: String, isQuoted: Bool)]
            if let knownValues = valuesByNode[encodedNode] {
                values = knownValues
            } else {
                let node = decodedScalarNode(encodedNode)
                    ?? (try? decoder.decode(BaseFrontmatterNode.self, from: Data(encodedNode.utf8))) // An unreadable row: not counted.
                values = node.map(scalarTexts)?.compactMap { text, isPlain in
                    let trimmed = text.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty, query.isEmpty || contains(trimmed, query) else { return nil }
                    return (folded: trimmed.lowercased(), spelling: trimmed, isQuoted: !isPlain)
                } ?? []
                valuesByNode[encodedNode] = values
            }
            for value in values {
                usesByValue[value.folded, default: ValueUse()].countsBySpelling[value.spelling, default: 0] += 1
                if value.isQuoted { usesByValue[value.folded]?.quotedCountsBySpelling[value.spelling, default: 0] += 1 }
                guard usesByValue[value.folded]?.lastNoteNumber != noteNumber else { continue }
                usesByValue[value.folded]?.lastNoteNumber = noteNumber
                usesByValue[value.folded]?.noteCount += 1
            }
        }
        let counts = usesByValue.map { folded, use in use.count(ofValue: folded) }
        return Array(counts.sorted { left, right in
            left.fileCount != right.fileCount ? left.fileCount > right.fileCount : left.value.localizedStandardCompare(right.value) == .orderedAscending
        }.prefix(limit))
    }

    /// A value's texts and whether each is written without quotes: the value itself, or each item of a list; nested
    /// mappings and `null` have none.
    private nonisolated static func scalarTexts(of node: BaseFrontmatterNode) -> [(text: String, isPlain: Bool)] {
        switch node {
        case .scalar(let text, let isPlain):
            // Read as text, which tells a `null` without looking for a number or a date.
            if NoteProperties.value(ofScalarText: text, isPlain: isPlain, declaredType: .text) == .empty { return [] }
            return [(text, isPlain)]
        case .sequence(let items):
            return items.flatMap { item in
                if case .scalar = item { return scalarTexts(of: item) }
                return []
            }
        case .mapping:
            return []
        }
    }

    private nonisolated static func contains(_ text: String, _ query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
