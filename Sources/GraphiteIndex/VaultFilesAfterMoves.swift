/**
 * File: VaultFilesAfterMoves.swift
 * --------------------------------
 * Layer: Index
 * Description: Which file a link reaches once files have moved, asked before anything moves: a renamed file may take a
 *              name other notes write for another file, and their links then need the whole path to keep it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

/// The vault's files as a planned move leaves them: the index's, without the moved files' old paths and with their new ones.
struct VaultFilesAfterMoves: Sendable {
    private let moves: [VaultPath: VaultPath]
    private let previousPaths: Set<String>
    private let newPathsByFoldedName: [String: [VaultPath]]

    init(moves: [VaultPath: VaultPath]) {
        self.moves = moves
        previousPaths = Set(moves.keys.map(\.rawValue))
        newPathsByFoldedName = Dictionary(grouping: moves.values) { newPath in WikiLinkResolver.caseFoldedKey(newPath.name) }
    }

    /// Where a file of the index is after the move.
    fileprivate func path(after path: String) throws -> String {
        let path = try VaultPath(path)
        return (moves[path] ?? path).rawValue
    }

    /// The files called `foldedName` after the move, of which the index knows `indexedPaths`.
    fileprivate func files(named foldedName: String, indexedPaths: [String]) -> [String] {
        indexedPaths.filter { path in !previousPaths.contains(path) } + newPathsByFoldedName[foldedName, default: []].map(\.rawValue)
    }
}

extension VaultIndex {
    /// The indexed files called as one of `newPaths` is, and the notes with an alias that reads as one or that a moved note
    /// has too, other than `movedPaths`: links that reach them by that name may reach a moved file instead, once it has the
    /// name or is the closest of those with the alias.
    func files(sharingNamesOf newPaths: Set<VaultPath>, besides movedPaths: Set<VaultPath>) throws -> Set<VaultPath> {
        // `[[Report.pdf]]` means the PDF, or the note `Report.pdf.md` when there is none.
        let names = Set(newPaths.flatMap { path in
            [path.name, DocumentKind(path: path) == .markdown ? path.stem : path.name + ".md"].map(Self.foldedKey)
        }).sorted()
        let aliases = Set(newPaths.map { path in Self.foldedKey(path.stem) }).union(try foldedAliases(ofAnyOf: movedPaths)).sorted()
        return try readThroughTheWriter { database in
            var paths = Set<VaultPath>()
            func collect(_ values: [String], from query: String) throws {
                for start in stride(from: 0, to: values.count, by: Self.destinationsReadTogether) {
                    let group = Array(values[start..<min(start + Self.destinationsReadTogether, values.count)])
                    let found = try String.fetchAll(database, sql: query + " IN (\(databaseQuestionMarks(count: group.count)))",
                                                    arguments: StatementArguments(group))
                    paths.formUnion(try found.map(VaultPath.init))
                }
            }
            try collect(names, from: "SELECT path FROM files WHERE folded_name")
            try collect(aliases, from: "SELECT path FROM aliases WHERE folded_alias")
            return paths.subtracting(movedPaths)
        }
    }

    /// The file a link written `path` in `source` reaches among `files`, by the rules of `resolvedPaths`; `path` has no
    /// heading and is already percent-decoded. Nil when no file answers.
    nonisolated func resolve(_ path: String, from source: VaultPath, isWiki: Bool, among files: VaultFilesAfterMoves) async throws -> VaultPath? {
        try await readOnAReader { database in
            for candidate in WikiLinkResolver.directCandidates(target: Self.resolvableTarget(ofStored: path, isWiki: isWiki), source: source, isWiki: isWiki) {
                let key = Self.foldedKey(candidate.rawValue)
                let indexed = try database.cachedPaths("SELECT path FROM files WHERE folded_path = ? ORDER BY path LIMIT 50", arguments: [key])
                let reached = files.files(named: Self.foldedKey(candidate.name), indexedPaths: indexed).filter { file in Self.foldedKey(file) == key }
                if let file = reached.first(where: { file in file == candidate.rawValue }) ?? reached.first { return try VaultPath(file) }
            }
            let part = WikiLinkResolver.comparisonKey(path)
            guard !part.isEmpty, !part.contains(":") else { return nil }
            for fileName in WikiLinkResolver.fileNameVariants(for: part) {
                let pathEnding = Self.foldedKey(fileName.hasPrefix("/") ? String(fileName.drop { character in character == "/" }) : fileName)
                guard let foldedName = pathEnding.split(separator: "/").last.map(String.init) else { continue }
                let indexed = try database.cachedPaths("SELECT path FROM files WHERE folded_name = ?", arguments: [foldedName])
                let named = files.files(named: foldedName, indexedPaths: indexed).filter { file in
                    let key = Self.foldedKey(file)
                    return !part.contains("/") || key == pathEnding || (!fileName.hasPrefix("/") && key.hasSuffix("/" + pathEnding))
                }
                if let closest = WikiLinkResolver.closestFirst(named, toNoteAt: source).first { return try VaultPath(closest) }
                guard isWiki, !part.contains("/") else { continue }
                let aliased = try database.cachedPaths("SELECT path FROM aliases WHERE folded_alias = ?", arguments: [Self.foldedKey(part)])
                    .map(files.path(after:))
                if let closest = WikiLinkResolver.closestFirst(aliased, toNoteAt: source).first { return try VaultPath(closest) }
            }
            return nil
        }
    }

    /// Whether a file made at `path` would take a note's link to another file, one that gives its name or the end of its path:
    /// `![[Photo.png]]` means the closest file of that name, so a new photo of a common name could show in a note written long
    /// before.
    public nonisolated func wouldTakeLinks(aFileMadeAt path: VaultPath) async throws -> Bool {
        let links = try await readOnAReader { database in
            let name = Self.foldedKey(path.name)
            guard try Bool.fetchOne(database, sql: "SELECT EXISTS (SELECT 1 FROM files WHERE folded_name = ?)", arguments: [name]) == true else {
                return [(target: String, source: VaultPath, isWiki: Bool)]()
            }
            let candidateTargets = try Self.foldedLinkTargetCandidates(for: path, in: database)
            let (query, arguments) = Self.linkRowsQuery(candidateTargets: candidateTargets, relativeEndings: [], includesPropertyLinks: true)
            return try Row.fetchAll(database, sql: query, arguments: arguments).map { row in (row["target"], try VaultPath(row["source"]), row["isWiki"]) }
        }
        let filesWithNewOne = VaultFilesAfterMoves(moves: [path: path])
        for (link, target) in zip(links, try await resolveFirst(links)) where target != nil && target != path {
            if try await resolve(link.target, from: link.source, isWiki: link.isWiki, among: filesWithNewOne) == path { return true }
        }
        return false
    }

    /// Link targets are stored without the spaces around them (`[[Note | shown]]`): notes read before that are read again.
    static func registerTrimmedLinkTargetsMigration(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("trimmed-link-targets-18") { database in
            try database.execute(sql: """
                UPDATE files SET size = -1 WHERE path IN (SELECT source FROM links WHERE target <> trim(target)
                                                          UNION SELECT path FROM property_links WHERE target <> trim(target))
                """)
        }
    }
}
