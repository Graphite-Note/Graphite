/**
 * File: LinkGraph.swift
 * ---------------------
 * Layer: Core
 * Description: The notes of a vault and the links between them, as the graph view filters and walks them.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.6
 * Date: 22/12/2026
 */

import Foundation

/// A note, attachment, tag or link target without a file, as Obsidian's graph view shows it.
public struct GraphNode: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case note, attachment, tag
        /// A link to a file that does not exist.
        case unresolved
    }

    /// The vault path, `#tag` for a tag, or the written link target for an unresolved link.
    public let id: String
    public let kind: Kind

    public init(id: String, kind: Kind) {
        self.id = id
        self.kind = kind
    }

    public static func file(_ path: VaultPath) -> GraphNode {
        GraphNode(id: path.rawValue, kind: DocumentKind(path: path) == .markdown ? .note : .attachment)
    }

    public var path: VaultPath? {
        kind == .note || kind == .attachment ? try? VaultPath(id) : nil
    }

    /// The name shown beside the node: a note without `.md`, a file with its extension.
    public var title: String {
        switch kind {
        case .note: path?.stem ?? id
        case .attachment: path?.name ?? id
        case .tag, .unresolved: id
        }
    }
}

/// A link between two nodes, by their identifiers. A graph keeps at most one per pair and
/// direction.
public struct GraphEdge: Hashable, Sendable {
    public let source: String
    public let target: String

    public init(source: String, target: String) {
        self.source = source
        self.target = target
    }
}

/// What Obsidian's graph view filters show.
public struct GraphFilterOptions: Equatable, Sendable {
    /// Keeps the files whose path contains every word, ignoring case and accents. As in
    /// Obsidian's search, `tag:#name` keeps the files with that tag or a tag nested under
    /// it, `path:` names a word of the path, `file:` a word of the file name, `-` before a word
    /// leaves out the files that match it, `OR` joins alternatives, and quotes keep spaces in a word.
    public var searchText = ""
    public var showsTags = false
    public var showsAttachments = false
    /// Hides links to files that do not exist.
    public var showsExistingFilesOnly = true
    /// Shows files without any link.
    public var showsOrphans = true

    public init(searchText: String = "", showsTags: Bool = false, showsAttachments: Bool = false,
                showsExistingFilesOnly: Bool = true, showsOrphans: Bool = true) {
        self.searchText = searchText
        self.showsTags = showsTags
        self.showsAttachments = showsAttachments
        self.showsExistingFilesOnly = showsExistingFilesOnly
        self.showsOrphans = showsOrphans
    }
}

/// Which links around a note Obsidian's local graph follows.
public struct LocalGraphOptions: Equatable, Sendable {
    /// How many links away from the note to go.
    public var depth = 1
    public var followsIncomingLinks = true
    public var followsOutgoingLinks = true
    /// Also shows the links between the notes found, not only those on the way out.
    public var showsNeighborLinks = true

    public init(depth: Int = 1, followsIncomingLinks: Bool = true, followsOutgoingLinks: Bool = true, showsNeighborLinks: Bool = true) {
        self.depth = depth
        self.followsIncomingLinks = followsIncomingLinks
        self.followsOutgoingLinks = followsOutgoingLinks
        self.showsNeighborLinks = showsNeighborLinks
    }
}

/// The notes of a vault and the links between them.
///
/// Each link is kept as the places of its two nodes in `nodes`, so that filtering, counting and laying out a graph
/// follow a link without looking its ends up by name.
public struct LinkGraph: Equatable, Sendable {
    /// A link by the places of its nodes in `nodes`.
    public struct NodeLink: Hashable, Sendable {
        private let storedSource: Int32
        private let storedTarget: Int32

        public var source: Int { Int(storedSource) }
        public var target: Int { Int(storedTarget) }

        public init(source: Int, target: Int) {
            storedSource = Int32(source)
            storedTarget = Int32(target)
        }
    }

    /// The nodes, each identifier once.
    public let nodes: [GraphNode]
    /// The links between the nodes, at most one per pair and direction, none from a node to itself.
    public let nodeLinks: [NodeLink]

    /// The links by the identifiers of their nodes, made for each read.
    public var edges: [GraphEdge] {
        nodeLinks.map { link in GraphEdge(source: nodes[link.source].id, target: nodes[link.target].id) }
    }

    public init(nodes: [GraphNode], edges: [GraphEdge]) {
        var builder = LinkGraphBuilder(nodes: nodes)
        for edge in edges {
            guard let source = builder.index(of: edge.source), let target = builder.index(of: edge.target) else { continue }
            builder.addLink(from: source, to: target)
        }
        self = builder.graph()
    }

    /// Nodes and links that already keep the rules of `nodes` and `nodeLinks`.
    init(distinctNodes: [GraphNode], distinctLinks: [NodeLink]) {
        nodes = distinctNodes
        nodeLinks = distinctLinks
    }

    /// The graph with its files, the links between them, links to files that do not
    /// exist, and each file's tags. Link and tag targets need not be among `files`.
    public static func build(files: [VaultPath], links: [(source: VaultPath, target: VaultPath)], unresolvedLinks: [(source: VaultPath, target: String)],
                             tags: [(path: VaultPath, tag: String)]) -> LinkGraph {
        var builder = LinkGraphBuilder(nodes: files.map(GraphNode.file))
        for link in links {
            guard let source = builder.index(of: link.source.rawValue), let target = builder.index(of: link.target.rawValue) else { continue }
            builder.addLink(from: source, to: target)
        }
        for link in unresolvedLinks {
            let target = builder.indexOfUnresolvedTarget(link.target)
            if let source = builder.index(of: link.source.rawValue) { builder.addLink(from: source, to: target) }
        }
        for assignment in tags {
            let tag = builder.indexOfTag(assignment.tag)
            if let source = builder.index(of: assignment.path.rawValue) { builder.addLink(from: source, to: tag) }
        }
        return builder.graph()
    }

    /// The part of the graph with the nodes `isKept` marks, by their places, and the links `keepsLink` keeps of those
    /// between them, in the same order.
    func keeping(_ isKept: [Bool], linksWhere keepsLink: (_ linkIndex: Int) -> Bool = { _ in true }) -> LinkGraph {
        var keptNodes: [GraphNode] = []
        var placeAfterwards = Array(repeating: 0, count: nodes.count)
        for index in nodes.indices where isKept[index] {
            placeAfterwards[index] = keptNodes.count
            keptNodes.append(nodes[index])
        }
        var keptLinks: [NodeLink] = []
        for (linkIndex, link) in nodeLinks.enumerated() where isKept[link.source] && isKept[link.target] && keepsLink(linkIndex) {
            keptLinks.append(NodeLink(source: placeAfterwards[link.source], target: placeAfterwards[link.target]))
        }
        return LinkGraph(distinctNodes: keptNodes, distinctLinks: keptLinks)
    }

    /// What a graph shows, as the corner of the graph view names it.
    public struct Counts: Equatable, Sendable {
        public var notes = 0
        public var attachments = 0
        public var tags = 0
        /// Link targets without a file.
        public var unresolved = 0
        /// The lines between files and link targets, a pair linked both ways counted once.
        /// A tag's lines say which notes carry it and are not counted.
        public var links = 0

        public init(notes: Int = 0, attachments: Int = 0, tags: Int = 0, unresolved: Int = 0, links: Int = 0) {
            self.notes = notes
            self.attachments = attachments
            self.tags = tags
            self.unresolved = unresolved
            self.links = links
        }
    }

    public var counts: Counts {
        var counts = Counts()
        var isTag = Array(repeating: false, count: nodes.count)
        for (index, node) in nodes.enumerated() {
            switch node.kind {
            case .note: counts.notes += 1
            case .attachment: counts.attachments += 1
            case .tag:
                counts.tags += 1
                isTag[index] = true
            case .unresolved: counts.unresolved += 1
            }
        }
        var linkedPairs: Set<NodeLink> = []
        linkedPairs.reserveCapacity(nodeLinks.count)
        for link in nodeLinks where !isTag[link.source] && !isTag[link.target] {
            linkedPairs.insert(link.source < link.target ? link : NodeLink(source: link.target, target: link.source))
        }
        counts.links = linkedPairs.count
        return counts
    }

    /// How many links each node has, in either direction, by the node's place in `nodes`.
    public var linkCountsByNode: [Int] {
        var linkCounts = Array(repeating: 0, count: nodes.count)
        for link in nodeLinks {
            linkCounts[link.source] += 1
            linkCounts[link.target] += 1
        }
        return linkCounts
    }

    /// How many links each node with a link has, by its identifier.
    public var linkCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for (node, linkCount) in zip(nodes, linkCountsByNode) where linkCount > 0 { counts[node.id] = linkCount }
        return counts
    }

    /// The graph with what the filters hide left out. Files matched by the search keep
    /// their tags and unresolved links; a node the filters leave without links is an orphan.
    public func filtered(by options: GraphFilterOptions) -> LinkGraph {
        let search = GraphSearch(options.searchText)
        let tagsByFile = search.usesTags ? foldedTagsByFile : [:]
        var isKept = nodes.enumerated().map { index, node -> Bool in
            switch node.kind {
            case .note: break
            case .attachment: if !options.showsAttachments { return false }
            case .tag: return options.showsTags
            case .unresolved: return !options.showsExistingFilesOnly
            }
            return search.isEmpty || search.matches(path: node.id, tags: tagsByFile[index] ?? [])
        }
        var isLinked = Array(repeating: false, count: nodes.count)
        for link in nodeLinks where isKept[link.source] && isKept[link.target] {
            isLinked[link.source] = true
            isLinked[link.target] = true
        }
        for index in nodes.indices where isKept[index] && !isLinked[index] {
            // Tags and unresolved links belong to files: without a linking file, they go.
            isKept[index] = switch nodes[index].kind {
            case .tag, .unresolved: false
            case .note, .attachment: options.showsOrphans
            }
        }
        return keeping(isKept)
    }

    /// The group that colors each file, by the file's identifier: the first of `queries`
    /// whose search the file matches, as Obsidian colors a node by the first group in its
    /// list. Tags and link targets without a file keep their own colors, and a group
    /// without words colors nothing. Read it on the whole vault's graph, so that a group's
    /// `tag:` words match while the filters hide tags.
    public func colorGroupIndexes(for queries: [String]) -> [String: Int] {
        let searches = queries.map(GraphSearch.init)
        guard searches.contains(where: { search in !search.isEmpty }) else { return [:] }
        let tagsByFile = searches.contains { search in search.usesTags } ? foldedTagsByFile : [:]
        var groupIndexes: [String: Int] = [:]
        for (index, node) in nodes.enumerated() {
            switch node.kind {
            case .note, .attachment: break
            case .tag, .unresolved: continue
            }
            let foldedPath = GraphSearch.fold(node.id)
            let tags = tagsByFile[index] ?? []
            groupIndexes[node.id] = searches.firstIndex { search in !search.isEmpty && search.matches(foldedPath: foldedPath, tags: tags) }
        }
        return groupIndexes
    }

    /// Each file's tags, folded as the search folds its words (`#course/vlsi`), by the file's place in `nodes`.
    private var foldedTagsByFile: [Int: [String]] {
        var foldedTags: [Int: String] = [:]
        for (index, node) in nodes.enumerated() where node.kind == .tag { foldedTags[index] = GraphSearch.fold(node.id) }
        var tagsByFile: [Int: [String]] = [:]
        for link in nodeLinks {
            if let tag = foldedTags[link.target] { tagsByFile[link.source, default: []].append(tag) }
        }
        return tagsByFile
    }

    /// The nodes within `options.depth` links of `center`, as Obsidian's local graph shows
    /// them. Empty when the center is not in the graph.
    public func neighborhood(of center: String, options: LocalGraphOptions) -> LinkGraph {
        guard let centerIndex = nodes.firstIndex(where: { node in node.id == center }) else { return LinkGraph(nodes: [], edges: []) }
        // How many links away each node reached so far is; the links are read once per level.
        var distances = [Int?](repeating: nil, count: nodes.count)
        distances[centerIndex] = 0
        var isFollowed = Array(repeating: false, count: nodeLinks.count)
        for distance in 0..<max(options.depth, 0) {
            var reachesFurther = false
            for (linkIndex, link) in nodeLinks.enumerated() {
                if options.followsOutgoingLinks, distances[link.source] == distance {
                    isFollowed[linkIndex] = true
                    if distances[link.target] == nil {
                        distances[link.target] = distance + 1
                        reachesFurther = true
                    }
                }
                if options.followsIncomingLinks, distances[link.target] == distance {
                    isFollowed[linkIndex] = true
                    if distances[link.source] == nil {
                        distances[link.source] = distance + 1
                        reachesFurther = true
                    }
                }
            }
            guard reachesFurther else { break }
        }
        return keeping(distances.map { distance in distance != nil }) { linkIndex in options.showsNeighborLinks || isFollowed[linkIndex] }
    }
}

/// The graph's filter read as Obsidian's search reads it, as far as the graph can use it: words
/// of the path, `file:` words of the file name, `path:` words, and `tag:` tags, each of which a
/// file must match, ignoring case and accents. A `-` before any of them leaves out the files that
/// match it, and `OR` joins alternatives: a file is kept when it matches all the words of one of
/// them. Content words, regular expressions and brackets are not read here.
struct GraphSearch {
    private enum Condition {
        case pathWord(String)
        case fileName(String)
        /// A tag with its `#`, folded.
        case tag(String)
    }

    private struct Term {
        let isExcluded: Bool
        let condition: Condition
    }

    private var alternatives: [[Term]] = []

    init(_ text: String) {
        var current: [Term] = []
        for word in Self.words(text) {
            if word == "OR" {
                if !current.isEmpty { alternatives.append(current) }
                current = []
            } else if let term = Self.term(from: Self.fold(word)) {
                current.append(term)
            }
        }
        if !current.isEmpty { alternatives.append(current) }
    }

    private static func term(from foldedWord: String) -> Term? {
        var word = Substring(foldedWord)
        let isExcluded = word.count > 1 && word.hasPrefix("-")
        if isExcluded { word = word.dropFirst() }
        if word.hasPrefix("tag:") {
            let tag = word.dropFirst("tag:".count)
            guard !tag.isEmpty, tag != "#" else { return nil }
            return Term(isExcluded: isExcluded, condition: .tag(tag.hasPrefix("#") ? String(tag) : "#" + tag))
        }
        if word.hasPrefix("path:") {
            guard word.count > "path:".count else { return nil }
            return Term(isExcluded: isExcluded, condition: .pathWord(String(word.dropFirst("path:".count))))
        }
        if word.hasPrefix("file:") {
            guard word.count > "file:".count else { return nil }
            return Term(isExcluded: isExcluded, condition: .fileName(String(word.dropFirst("file:".count))))
        }
        return Term(isExcluded: isExcluded, condition: .pathWord(String(word)))
    }

    /// Whether a term needs the files' tags.
    var usesTags: Bool {
        alternatives.contains { terms in terms.contains { term in if case .tag = term.condition { true } else { false } } }
    }

    /// The words of the filter, a quoted part one word with its spaces (`path:"Mes Cours/"`).
    static func words(_ text: String) -> [String] {
        var words: [String] = []
        var word = ""
        var isQuoted = false
        for character in text {
            if character == "\"" {
                isQuoted.toggle()
            } else if character.isWhitespace && !isQuoted {
                if !word.isEmpty { words.append(word) }
                word = ""
            } else {
                word.append(character)
            }
        }
        if !word.isEmpty { words.append(word) }
        return words
    }

    /// The text without case and accents. Most paths are plain ASCII, where only the capitals change.
    static func fold(_ text: String) -> String {
        if text.utf8.allSatisfy({ byte in byte < 0x80 }) { return text.lowercased() }
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Whether the filter has no words, so that it keeps every file and a group colors none.
    var isEmpty: Bool { alternatives.isEmpty }

    /// Whether a file with this path and these folded tags is kept; a tag also matches the
    /// tags nested under it, as `tag:#course` matches `#course/vlsi`.
    func matches(path: String, tags fileTags: [String]) -> Bool {
        matches(foldedPath: Self.fold(path), tags: fileTags)
    }

    /// `matches(path:tags:)` for a path already folded, as when one file is matched against
    /// several searches.
    func matches(foldedPath: String, tags fileTags: [String]) -> Bool {
        guard !alternatives.isEmpty else { return true }
        return alternatives.contains { terms in
            terms.allSatisfy { term in
                let isMatch: Bool
                switch term.condition {
                case .pathWord(let word): isMatch = foldedPath.contains(word)
                case .fileName(let word): isMatch = (foldedPath.split(separator: "/").last ?? foldedPath[...]).contains(word)
                case .tag(let tag): isMatch = fileTags.contains { fileTag in fileTag == tag || fileTag.hasPrefix(tag + "/") }
                }
                return isMatch != term.isExcluded
            }
        }
    }
}
