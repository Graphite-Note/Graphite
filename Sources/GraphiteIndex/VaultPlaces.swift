/**
 * File: VaultPlaces.swift
 * -----------------------
 * Layer: Index
 * Description: Every note one of `propertyNames` places (`PlacedNote.propertyNames(vaultRoot:)`), with its icon, for the map.
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.7
 * Date: 27/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Every note one of `propertyNames` places (`PlacedNote.propertyNames(vaultRoot:)`), for
    /// the map view. Only those properties' rows are read, through the index on their key, so
    /// the cost follows the number of placed notes rather than the vault's size. Read on a reader, so the map
    /// does not wait for a scan's writes.
    public nonisolated func placedNotes(propertyNames: [String] = PlacedNote.defaultPropertyNames) async throws -> [PlacedNote] {
        guard !propertyNames.isEmpty else { return [] }
        // The note's `icon` is read with its place, for its marker.
        let readNames = propertyNames + [NoteIcon.propertyKey]
        return try await readOnAReader { database in
            let condition = readNames.map { _ in "key = ? COLLATE NOCASE" }.joined(separator: " OR ")
            let rows = try Row.fetchAll(database, sql: "SELECT path, key, node FROM properties WHERE \(condition) ORDER BY path, position",
                                        arguments: StatementArguments(readNames))
            let decoder = JSONDecoder()
            var entriesByPath: [String: [BaseFrontmatterEntry]] = [:]
            var orderedPaths: [String] = []
            for row in rows {
                let encodedNode: String = row["node"]
                // A row that does not decode is a stale cache entry; that property is skipped.
                guard let node = Self.decodedScalarNode(encodedNode) ?? (try? decoder.decode(BaseFrontmatterNode.self, from: Data(encodedNode.utf8))) else { continue }
                let pathText: String = row["path"]
                if entriesByPath[pathText] == nil { orderedPaths.append(pathText) }
                entriesByPath[pathText, default: []].append(BaseFrontmatterEntry(key: row["key"], node: node))
            }
            return orderedPaths.flatMap { pathText -> [PlacedNote] in
                let entries = entriesByPath[pathText] ?? []
                guard let path = try? VaultPath(pathText) else { return [] } // No path: a stale cache entry.
                let places = PlacedNote.coordinates(in: entries, propertyNames: propertyNames, source: path)
                let icon = places.isEmpty ? nil : PlacedNote.icon(in: entries)
                return places.enumerated().map { placeIndex, place in PlacedNote(path: path, coordinate: place, icon: icon, placeIndex: placeIndex) }
            }
        }
    }
}
