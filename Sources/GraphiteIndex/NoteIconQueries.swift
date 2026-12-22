/**
 * File: NoteIconQueries.swift
 * ---------------------------
 * Layer: Index
 * Description: Every note's icon from its `icon` property, read in one query through the index on property keys, so
 *              a vault without icons costs one query that finds no rows.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import Foundation
import GRDB
import GraphiteCore

extension VaultIndex {
    /// At most this many notes' icons are read: beyond it the first notes by path keep theirs, which bounds the
    /// catalog's memory in a vault of any size.
    public static let maximumNoteIconsRead = 50_000

    /// The icon of every note whose `icon` property (in any capitals) names one Graphite can draw (`NoteIcon`).
    /// Only that property's rows are read, so the cost follows the number of notes with an icon.
    public nonisolated func noteIcons() async throws -> [VaultPath: NoteIcon] {
        let rows = try await readOnAReader { database in
            try Row.fetchAll(database, sql: "SELECT path, node FROM properties WHERE key = ? COLLATE NOCASE ORDER BY path LIMIT ?",
                             arguments: [NoteIcon.propertyKey, Self.maximumNoteIconsRead])
                .map { row -> (path: String, node: String) in (row["path"], row["node"]) }
        }
        return try await resolvingPictureLinks(in: Self.noteIcons(fromRows: rows))
    }

    /// The icons with each picture of the vault named by its path in the vault, found from its note as an embed is; a
    /// picture no file answers is no icon.
    /// All in one read: a read of its own for each picture waited for a reader each time.
    nonisolated func resolvingPictureLinks(in icons: [VaultPath: NoteIcon]) async throws -> [VaultPath: NoteIcon] {
        let linkTargets = icons.compactMapValues { icon -> String? in
            guard case .picture(.vaultFile(let linkTarget)) = icon else { return nil }
            return linkTarget
        }
        guard !linkTargets.isEmpty else { return icons }
        return try await readOnAReader { database in
            var resolvedIcons = icons
            // Notes of one folder that name the same picture reach the same file: it is looked up once for them.
            var iconsByFolder: [VaultPath: [String: NoteIcon?]] = [:]
            for (notePath, linkTarget) in linkTargets {
                let folder = notePath.parent
                if let knownIcon = iconsByFolder[folder]?[linkTarget] {
                    resolvedIcons[notePath] = knownIcon
                    continue
                }
                let link = NoteBanner.pictureLink(toTarget: linkTarget)
                let picturePath = try Self.resolvedPaths(link.target, from: notePath, isWiki: link.isWiki, in: database).first
                let icon = picturePath.map { path in NoteIcon.picture(.vaultFile(linkTarget: path.rawValue)) }
                iconsByFolder[folder, default: [:]][linkTarget] = .some(icon)
                resolvedIcons[notePath] = icon
            }
            return resolvedIcons
        }
    }

    /// The icons of decoded rows: a scalar that names an icon; a list, a mapping or an unreadable row names none.
    nonisolated static func noteIcons(fromRows rows: [(path: String, node: String)]) -> [VaultPath: NoteIcon] {
        let decoder = JSONDecoder()
        func icon(ofNode encodedNode: String) -> NoteIcon? {
            guard let node = decodedScalarNode(encodedNode)
                    ?? (try? decoder.decode(BaseFrontmatterNode.self, from: Data(encodedNode.utf8))), // Unreadable: no icon.
                  case .scalar(let text, _) = node else { return nil }
            return NoteIcon(propertyText: text)
        }
        var iconsByPath: [VaultPath: NoteIcon] = [:]
        // A vault has far fewer icons than notes with one: each written value is read once.
        var iconsByNode: [String: NoteIcon?] = [:]
        for row in rows {
            let rowIcon: NoteIcon?
            if let knownIcon = iconsByNode[row.node] {
                rowIcon = knownIcon
            } else {
                rowIcon = icon(ofNode: row.node)
                iconsByNode[row.node] = .some(rowIcon)
            }
            guard let rowIcon, let path = try? VaultPath(row.path) else { continue } // A stored path that does not parse names no note.
            iconsByPath[path] = rowIcon
        }
        return iconsByPath
    }
}
