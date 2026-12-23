/**
 * File: LinkGraphBuilder.swift
 * ----------------------------
 * Layer: Core
 * Description: Collects a graph's nodes and links, each node known by its place once its name has been looked up.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Collects the nodes and links of a `LinkGraph`. A node is looked up by its name once and then known by its place, so
/// that a vault's many links to the same notes cost a comparison of numbers each.
public struct LinkGraphBuilder: Sendable {
    private var nodes: [GraphNode] = []
    private var indexByIdentifier: [String: Int] = [:]
    private var links: [LinkGraph.NodeLink] = []
    private var addedLinks: Set<LinkGraph.NodeLink> = []
    /// The nodes of link targets without a file and of tags, by the name in small letters: they are merged ignoring
    /// capitals, as Obsidian merges them.
    private var indexByUnresolvedKey: [String: Int] = [:]
    private var indexByTagKey: [String: Int] = [:]

    /// Starts with these nodes, a repeated identifier kept once.
    public init(nodes: [GraphNode]) {
        self.nodes.reserveCapacity(nodes.count)
        indexByIdentifier.reserveCapacity(nodes.count)
        for node in nodes { _ = indexAfterAdding(node) }
    }

    /// The place of the node with this identifier.
    public func index(of identifier: String) -> Int? { indexByIdentifier[identifier] }

    /// The place of the node of a link target without a file, added when it is new. `[[New idea]]` and `[x](New%20idea.md)`
    /// lead to the same note, so it is named without its `.md`, as Obsidian names it.
    public mutating func indexOfUnresolvedTarget(_ target: String) -> Int {
        let noteEnding = ".md"
        let isWrittenWithEnding = target.count > noteEnding.count && target.suffix(noteEnding.count).lowercased() == noteEnding
        let name = isWrittenWithEnding ? String(target.dropLast(noteEnding.count)) : target
        let key = name.lowercased()
        if let index = indexByUnresolvedKey[key] { return index }
        let index = indexAfterAdding(GraphNode(id: name, kind: .unresolved))
        indexByUnresolvedKey[key] = index
        return index
    }

    /// The place of the node of a tag written without its `#`, added when it is new.
    public mutating func indexOfTag(_ tag: String) -> Int {
        let key = tag.lowercased()
        if let index = indexByTagKey[key] { return index }
        let index = indexAfterAdding(GraphNode(id: "#" + tag, kind: .tag))
        indexByTagKey[key] = index
        return index
    }

    /// Adds a link, unless it is there already or leads from a node to itself.
    public mutating func addLink(from source: Int, to target: Int) {
        guard source != target else { return }
        let link = LinkGraph.NodeLink(source: source, target: target)
        if addedLinks.insert(link).inserted { links.append(link) }
    }

    public func graph() -> LinkGraph { LinkGraph(distinctNodes: nodes, distinctLinks: links) }

    private mutating func indexAfterAdding(_ node: GraphNode) -> Int {
        if let index = indexByIdentifier[node.id] { return index }
        indexByIdentifier[node.id] = nodes.count
        nodes.append(node)
        return nodes.count - 1
    }
}
