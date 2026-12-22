/**
 * File: VaultLinkNames.swift
 * --------------------------
 * Layer: Index
 * Description: Which file of a vault a written link means, answered from the names of its files alone, without an index.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

/// The names of a vault's files, to resolve links by as the graph and the index do, for a program that has walked the vault's
/// folders and keeps no index. A link that names a note's alias has no answer here, as it has none in Obsidian.
public struct VaultLinkNames: Sendable {
    private let resolver: GraphLinkResolver
    private let paths: Set<VaultPath>

    public init(paths: [VaultPath]) {
        resolver = GraphLinkResolver(paths: paths)
        self.paths = Set(paths)
    }

    /// Whether the vault has a file at exactly this path, its letters' case included: how a canvas names the file of a card.
    public func contains(_ path: VaultPath) -> Bool { paths.contains(path) }

    /// The file a link means; nil when no file of the vault answers it.
    ///
    /// - Parameter target: As written, percent-encoded for a Markdown link, with or without its heading or block.
    public func file(for target: String, from source: VaultPath, isWiki: Bool) -> VaultPath? {
        resolver.resolve(target, from: source, isWiki: isWiki).first.flatMap { path in try? VaultPath(path) } // It came from a `VaultPath`.
    }
}
