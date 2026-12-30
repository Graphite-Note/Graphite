/**
 * File: VaultGraph.swift
 * ----------------------
 * Layer: Index
 * Description: Builds the graph view's data, and resolves links over names held in memory.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 30/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// Every file, the links between them (in note text and in properties, embeds
    /// included), links to files that do not exist, and each file's tags, for the graph view.
    /// Links resolve as they do everywhere else; a link that could mean several files is
    /// left out rather than drawn to one of them.
    ///
    /// Read on a reader connection of its own, so the whole-vault pass does not hold the
    /// index's writer from the saves and scans that wait for it.
    public nonisolated func linkGraph() async throws -> LinkGraph {
        try await readOnAReader { database in
            let resolver = try GraphLinkResolver(database: database)
            var builder = LinkGraphBuilder(nodes: resolver.paths.compactMap { path in (try? VaultPath(path)).map(GraphNode.file) })
            var targetByLink: [GraphLinkResolver.FolderLink: GraphLinkTarget] = [:]
            var links: [LinkGraph.NodeLink] = []
            var unresolvedLinks: [(source: Int, target: String)] = []
            var source = VaultPath.root
            var sourceIndex: Int?
            try GraphLinkResolver.readEveryLink(in: database) { linkSource, link in
                let target: GraphLinkTarget
                if let cached = targetByLink[link] {
                    target = cached
                } else {
                    target = Self.graphTarget(of: link, from: linkSource, resolver: resolver, builder: builder)
                    targetByLink[link] = target
                }
                // The links of a note mostly come together, so it is looked up about once.
                if linkSource != source {
                    source = linkSource
                    sourceIndex = builder.index(of: linkSource.rawValue)
                }
                guard let sourceIndex else { return }
                switch target {
                case .file(let index): links.append(LinkGraph.NodeLink(source: sourceIndex, target: index))
                // A path from the vault's root, as a relative link is stored, is named without its `/`.
                case .unresolved: unresolvedLinks.append((sourceIndex, link.target.hasPrefix("/") ? String(link.target.dropFirst()) : link.target))
                case .notDrawn: break
                }
            }
            // In the order of the notes, whichever was saved last, so that a graph is laid out alike each time it is read.
            links.sort { left, right in (left.source, left.target) < (right.source, right.target) }
            for link in links { builder.addLink(from: link.source, to: link.target) }
            unresolvedLinks.sort { left, right in (left.source, left.target) < (right.source, right.target) }
            for link in unresolvedLinks { builder.addLink(from: link.source, to: builder.indexOfUnresolvedTarget(link.target)) }
            let tags = try Row.fetchCursor(database, sql: "SELECT path, tag FROM tags")
            while let row = try tags.next() {
                let tagIndex = builder.indexOfTag(row[1])
                if let sourceIndex = builder.index(of: row[0]) { builder.addLink(from: sourceIndex, to: tagIndex) }
            }
            return builder.graph()
        }
    }

    /// What a link leads to in the graph, by the node's place.
    private enum GraphLinkTarget {
        case file(Int)
        case unresolved
        /// A web page, another app's link, or a target that names no node.
        case notDrawn
    }

    private static func graphTarget(of link: GraphLinkResolver.FolderLink, from source: VaultPath, resolver: GraphLinkResolver,
                                    builder: LinkGraphBuilder) -> GraphLinkTarget {
        // Web pages and other apps' links are not notes.
        guard !link.target.isEmpty, !isExternalLink(link.target) else { return .notDrawn }
        let resolved = resolver.resolve(resolvableTarget(ofStored: link.target, isWiki: link.isWiki), from: source, isWiki: link.isWiki)
        guard let path = resolved.first else { return .unresolved }
        return (try? VaultPath(path)).flatMap { destination in builder.index(of: destination.rawValue) }.map(GraphLinkTarget.file) ?? .notDrawn
    }

    /// The notes that embed any of `notes`, or embed a note that does, up to `levels` embeds
    /// away: what must draw again when these notes change. A superset, since an embed is matched
    /// by what it writes and not resolved; a note wrongly in it only draws once more.
    public nonisolated func notesEmbedding(_ notes: [VaultPath], throughLevels levels: Int) async throws -> Set<VaultPath> {
        try await readOnAReader { database in
            var embeddingNotes: Set<VaultPath> = []
            var notesThisLevel = notes
            for _ in 0..<levels where !notesThisLevel.isEmpty {
                var candidates: [String] = []
                for note in notesThisLevel { candidates += try Self.foldedLinkTargetCandidates(for: note, in: database) }
                let sources = try String.fetchAll(database,
                    sql: "SELECT DISTINCT source FROM links WHERE isEmbed = 1 AND folded_target IN (\(databaseQuestionMarks(count: candidates.count)))",
                                                  arguments: StatementArguments(candidates)).compactMap { source in
                    try? VaultPath(source) // A row with no valid path embeds nothing.
                }
                notesThisLevel = sources.filter { source in embeddingNotes.insert(source).inserted }
            }
            return embeddingNotes
        }
    }

    /// The resolver the graph uses, for tests that compare it with `resolve`.
    func graphLinkResolver() throws -> GraphLinkResolver {
        try readThroughTheWriter { database in try GraphLinkResolver(database: database) }
    }

    static func isExternalLink(_ target: String) -> Bool {
        // Most targets have no colon, which their bytes tell sooner than their characters.
        guard target.utf8.contains(UInt8(ascii: ":")), let colon = target.firstIndex(of: ":") else { return false }
        let scheme = target[..<colon]
        // `C:` alone is not a scheme worth treating as one, and schemes have no spaces.
        return scheme.count > 1 && scheme.allSatisfy { character in character.isLetter || character.isNumber || "+-.".contains(character) }
    }
}

/// `VaultIndex.resolvedPaths` over names held in memory: the graph resolves every link in
/// the vault, and a query per link takes seconds for a large vault. Names compare by the
/// folded keys the index stores (`VaultIndex.foldedKey`), ignoring case for every letter.
struct GraphLinkResolver: Sendable {
    /// A link as every note of one folder writes it, which means the same file from each of them.
    struct FolderLink: Hashable {
        let isWiki: Bool
        /// The folder's number among those of one `readEveryLink`: a number is compared sooner than a path, for each link of the vault.
        let folderNumber: Int
        let target: String
    }

    /// Every file, sorted as SQLite sorts them.
    let paths: [String]
    private let pathsByFoldedPath: [String: [String]]
    private let pathsByFoldedName: [String: [String]]
    private let pathsByFoldedAlias: [String: [String]]
    private let foldedPathsByPath: [String: String]

    init(database: Database) throws {
        var paths: [String] = []
        var pathsByFoldedPath: [String: [String]] = [:]
        var pathsByFoldedName: [String: [String]] = [:]
        var foldedPathsByPath: [String: String] = [:]
        let fileCount = try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM files") ?? 0
        paths.reserveCapacity(fileCount)
        pathsByFoldedPath.reserveCapacity(fileCount)
        pathsByFoldedName.reserveCapacity(fileCount)
        foldedPathsByPath.reserveCapacity(fileCount)
        // Read one row at a time and by column number: a copy of each row, searched by column name, takes longer than the reading.
        let files = try Row.fetchCursor(database, sql: "SELECT path, folded_path, folded_name FROM files ORDER BY path")
        while let row = try files.next() {
            let path: String = row[0]
            let foldedPath = (row[1] as String?) ?? VaultIndex.foldedKey(path)
            let foldedName = (row[2] as String?) ?? VaultIndex.foldedKey(VaultIndex.lastComponent(ofPath: path))
            paths.append(path)
            foldedPathsByPath[path] = foldedPath
            pathsByFoldedPath[foldedPath, default: []].append(path)
            pathsByFoldedName[foldedName, default: []].append(path)
        }
        var pathsByFoldedAlias: [String: [String]] = [:]
        for row in try Row.fetchAll(database, sql: "SELECT alias, folded_alias, path FROM aliases") {
            let foldedAlias = (row["folded_alias"] as String?) ?? VaultIndex.foldedKey(row["alias"] as String)
            pathsByFoldedAlias[foldedAlias, default: []].append(row["path"])
        }
        self.paths = paths
        self.pathsByFoldedPath = pathsByFoldedPath
        self.pathsByFoldedName = pathsByFoldedName
        self.pathsByFoldedAlias = pathsByFoldedAlias
        self.foldedPathsByPath = foldedPathsByPath
    }

    /// The resolver of a vault known only by its files' names, as a walk of its folders finds them. No note was read, so
    /// there are no aliases to resolve by.
    init(paths: [VaultPath]) {
        let sortedPaths = paths.map(\.rawValue).sorted { firstPath, secondPath in firstPath.utf8.lexicographicallyPrecedes(secondPath.utf8) }
        var pathsByFoldedPath: [String: [String]] = [:]
        var pathsByFoldedName: [String: [String]] = [:]
        var foldedPathsByPath: [String: String] = [:]
        for path in sortedPaths {
            let foldedPath = VaultIndex.foldedKey(path)
            foldedPathsByPath[path] = foldedPath
            pathsByFoldedPath[foldedPath, default: []].append(path)
            pathsByFoldedName[VaultIndex.lastComponent(ofPath: foldedPath), default: []].append(path)
        }
        self.paths = sortedPaths
        self.pathsByFoldedPath = pathsByFoldedPath
        self.pathsByFoldedName = pathsByFoldedName
        pathsByFoldedAlias = [:]
        self.foldedPathsByPath = foldedPathsByPath
    }

    /// Hands every link of the vault, in note text and in properties, to `body` with the note it is in. They come in the
    /// order their rows are stored, a note's mostly together, and one a note writes twice comes twice: sorting them by
    /// note made SQLite fetch the rows one by one from all over the table.
    static func readEveryLink(in database: Database, _ body: (_ source: VaultPath, _ link: FolderLink) throws -> Void) throws {
        let rows = try Row.fetchCursor(database, sql: VaultIndex.everyLinkQuery)
        var source = VaultPath.root, folderNumber = 0
        var numberByFolder: [VaultPath: Int] = [:]
        while let row = try rows.next() {
            let sourcePath: String = row[0]
            if sourcePath != source.rawValue {
                guard let nextSource = try? VaultPath(sourcePath) else { continue } // A row with no valid path links nothing.
                source = nextSource
                let folder = source.parent
                folderNumber = numberByFolder[folder] ?? numberByFolder.count
                numberByFolder[folder] = folderNumber
            }
            try body(source, FolderLink(isWiki: row[2], folderNumber: folderNumber, target: row[1]))
        }
    }

    /// The files a link may mean, the one it means first, as `VaultIndex.resolvedPaths` finds them.
    func resolve(_ target: String, from source: VaultPath, isWiki: Bool) -> [String] {
        resolvePlainName(target, from: source, isWiki: isWiki) ?? resolveByCandidates(target, from: source, isWiki: isWiki)
    }

    /// The answer of `resolveByCandidates` for a link that writes a plain name or partial path without an extension, when
    /// at most one file of the vault has that name; nil for every other link.
    ///
    /// Every candidate a link is tried as ends in the name it writes, so a file that alone has the name is the answer
    /// whichever candidate finds it, and with no such file only an alias is left.
    func resolvePlainName(_ target: String, from source: VaultPath, isWiki: Bool) -> [String]? {
        guard Self.isPlainName(target) else { return nil }
        let foldedTarget = VaultIndex.foldedKey(target)
        let foldedName = VaultIndex.lastComponent(ofPath: foldedTarget)
        guard pathsByFoldedName[foldedName] == nil else { return nil } // A file of this name without an extension.
        let isPartialPath = foldedName.utf8.count < foldedTarget.utf8.count
        guard let namedPaths = pathsByFoldedName[foldedName + ".md"] else {
            guard isWiki, !isPartialPath, let aliasedPaths = pathsByFoldedAlias[foldedTarget] else { return [] }
            return WikiLinkResolver.closestFirst(Array(Set(aliasedPaths)), toNoteAt: source)
        }
        guard namedPaths.count == 1 else { return nil }
        guard isPartialPath, let foldedPath = foldedPathsByPath[namedPaths[0]] else { return namedPaths }
        let pathSuffix = foldedTarget + ".md"
        return foldedPath == pathSuffix || foldedPath.hasSuffix("/" + pathSuffix) ? namedPaths : []
    }

    /// Whether a target is written in ASCII with nothing the resolver reads as more than a letter of a name: no extension
    /// or relative path, heading, block, encoding, scheme or name shown, and no slash but between two names.
    private static func isPlainName(_ target: String) -> Bool {
        var earlierByte = UInt8(ascii: "/")
        for byte in target.utf8 {
            switch byte {
            case UInt8(ascii: "."), UInt8(ascii: "#"), UInt8(ascii: "^"), UInt8(ascii: "|"), UInt8(ascii: "%"), UInt8(ascii: ":"), UInt8(ascii: "\\"):
                return false
            case UInt8(ascii: "/"), UInt8(ascii: " "): if earlierByte == UInt8(ascii: "/") { return false }
            case 0x21..<0x7F: break
            default: return false
            }
            earlierByte = byte
        }
        return earlierByte != UInt8(ascii: "/") && earlierByte != UInt8(ascii: " ")
    }

    /// `resolve` by every candidate in turn, for any link.
    func resolveByCandidates(_ target: String, from source: VaultPath, isWiki: Bool) -> [String] {
        for candidate in WikiLinkResolver.directCandidates(target: target, source: source, isWiki: isWiki) {
            // Files whose names differ only by case prefer the exact spelling, and are
            // otherwise returned together.
            let matches = Array((pathsByFoldedPath[VaultIndex.foldedKey(candidate.rawValue)] ?? []).prefix(50))
            guard !matches.isEmpty else { continue }
            let candidateKey = WikiLinkResolver.comparisonKey(candidate.rawValue)
            if let exactPath = matches.first(where: { path in WikiLinkResolver.comparisonKey(path) == candidateKey }) { return [exactPath] }
            return matches
        }
        let part = WikiLinkResolver.comparisonKey(VaultIndex.lookupPathPart(of: target, isWiki: isWiki))
        guard !part.isEmpty, !part.utf8.contains(UInt8(ascii: ":")) else { return [] }
        for fileName in WikiLinkResolver.fileNameVariants(for: part) {
            var matches: Set<String> = []
            if part.utf8.contains(UInt8(ascii: "/")) {
                // A partial path, such as `[[covers/Book cover.png]]`, names the end of a
                // path, or the whole path when it starts at the vault root (`[[/Folder/Note]]`).
                let isFromRoot = fileName.hasPrefix("/")
                let pathSuffix = VaultIndex.foldedKey(isFromRoot ? String(fileName.drop { character in character == "/" }) : fileName)
                // A path with this ending has the ending's file name too.
                for path in pathsByFoldedName[VaultIndex.lastComponent(ofPath: pathSuffix)] ?? [] {
                    guard let foldedPath = foldedPathsByPath[path] else { continue }
                    // A path from the root names that path only, as the index resolves it.
                    if foldedPath == pathSuffix || (!isFromRoot && foldedPath.hasSuffix("/" + pathSuffix)) { matches.insert(path) }
                }
            } else {
                // A file's own name goes before another note's alias, as in the index.
                let namedPaths = pathsByFoldedName[VaultIndex.foldedKey(fileName)] ?? []
                if !namedPaths.isEmpty { return WikiLinkResolver.closestFirst(namedPaths, toNoteAt: source) }
                if isWiki { matches.formUnion(pathsByFoldedAlias[VaultIndex.foldedKey(part)] ?? []) }
            }
            if !matches.isEmpty { return WikiLinkResolver.closestFirst(Array(matches), toNoteAt: source) }
        }
        return []
    }

    /// The files a link counts as a backlink of, by the rules of `VaultIndex.backlinkSources`:
    /// a target that spells a file's whole path names it, from any folder, and any other target
    /// names the one file it resolves to.
    func backlinkDestinations(ofTarget target: String, from source: VaultPath, isWiki: Bool) -> [String] {
        let foldedTarget = VaultIndex.foldedKey(target)
        var destinations = pathsByFoldedPath[foldedTarget] ?? []
        if target.hasPrefix("/") { destinations += pathsByFoldedPath[VaultIndex.foldedKey(String(target.dropFirst()))] ?? [] }
        let resolvedPaths = resolve(VaultIndex.resolvableTarget(ofStored: target, isWiki: isWiki), from: source, isWiki: isWiki)
        destinations += resolvedPaths.prefix(1)
        return destinations
    }
}
