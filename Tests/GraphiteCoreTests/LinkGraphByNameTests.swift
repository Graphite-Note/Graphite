/**
 * File: LinkGraphByNameTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Checks that the graph, which follows its links by the places of their nodes, builds, filters, counts and
 *              walks as following them by name does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

final class LinkGraphByNameTests: XCTestCase {
    /// A graph with every kind of node, repeated links, links to a node itself, and links whose ends are missing.
    private func generatedGraph(seed: UInt64) -> (nodes: [GraphNode], edges: [GraphEdge]) {
        var generator = SeededRandomNumberGenerator(seed: seed)
        let nodes = (0..<60).map { number -> GraphNode in
            switch number % 6 {
            case 0: GraphNode(id: "#topic\(number)", kind: .tag)
            case 1: GraphNode(id: "Missing \(number)", kind: .unresolved)
            case 2: GraphNode(id: "Pictures/Figure \(number).png", kind: .attachment)
            default: GraphNode(id: "Course \(number % 4)/Note \(number).md", kind: .note)
            }
        }
        let names = nodes.map(\.id) + ["Not in the graph.md"]
        let files = nodes.filter { node in node.kind == .note }.map(\.id) + ["Not in the graph.md"]
        let edges = (0..<150).map { _ in GraphEdge(source: files.randomElement(using: &generator) ?? "", target: names.randomElement(using: &generator) ?? "") }
        return (nodes + nodes.prefix(3), edges)
    }

    private let everyFilter = [false, true].flatMap { showsTags in
        [false, true].flatMap { showsAttachments in
            [false, true].flatMap { showsExistingFilesOnly in
                [false, true].flatMap { showsOrphans in
                    ["", "course", "path:\"Course 1/\"", "tag:#topic6 OR note", "-tag:#topic12"].map { searchText in
                        GraphFilterOptions(searchText: searchText, showsTags: showsTags, showsAttachments: showsAttachments,
                                           showsExistingFilesOnly: showsExistingFilesOnly, showsOrphans: showsOrphans)
                    }
                }
            }
        }
    }

    func testTheGraphKeepsEachNodeAndLinkOnceInTheirOrder() {
        for seed in 1...8 {
            let (nodes, edges) = generatedGraph(seed: UInt64(seed))
            let graph = LinkGraph(nodes: nodes, edges: edges), expected = GraphByName(nodes: nodes, edges: edges)
            XCTAssertEqual(graph.nodes, expected.nodes)
            XCTAssertEqual(graph.edges, expected.edges)
            XCTAssertEqual(graph.linkCounts, expected.linkCounts)
            XCTAssertEqual(graph.counts, expected.counts)
        }
    }

    func testFiltersKeepWhatFilteringByNameKeeps() {
        for seed in 1...4 {
            let (nodes, edges) = generatedGraph(seed: UInt64(seed))
            let graph = LinkGraph(nodes: nodes, edges: edges), byName = GraphByName(nodes: nodes, edges: edges)
            for filter in everyFilter {
                let shown = graph.filtered(by: filter), expected = byName.filtered(by: filter)
                XCTAssertEqual(shown.nodes, expected.nodes, "\(filter)")
                XCTAssertEqual(shown.edges, expected.edges, "\(filter)")
                XCTAssertEqual(shown.counts, expected.counts, "\(filter)")
            }
        }
    }

    func testLocalGraphsReachWhatFollowingNamesReaches() {
        for seed in 1...4 {
            let (nodes, edges) = generatedGraph(seed: UInt64(seed))
            let graph = LinkGraph(nodes: nodes, edges: edges), byName = GraphByName(nodes: nodes, edges: edges)
            for depth in 0...4 {
                for (incoming, outgoing) in [(true, true), (true, false), (false, true), (false, false)] {
                    for showsNeighborLinks in [true, false] {
                        let options = LocalGraphOptions(depth: depth, followsIncomingLinks: incoming, followsOutgoingLinks: outgoing,
                                                        showsNeighborLinks: showsNeighborLinks)
                        for center in ["Course 3/Note 3.md", "Course 0/Note 4.md", "#topic6"] {
                            let reached = graph.neighborhood(of: center, options: options), expected = byName.neighborhood(of: center, options: options)
                            XCTAssertEqual(reached.nodes, expected.nodes, "\(center) \(options)")
                            XCTAssertEqual(reached.edges, expected.edges, "\(center) \(options)")
                            let filter = GraphFilterOptions(showsTags: true)
                            XCTAssertEqual(graph.localGraph(of: center, filters: filter, options: options),
                                           graph.filtered(by: filter).neighborhood(of: center, options: options), "\(center) \(options)")
                        }
                    }
                }
            }
        }
    }
}

/// The graph by the names of its nodes alone: what `LinkGraph` must answer, written without a thought for its cost.
private struct GraphByName {
    var nodes: [GraphNode] = []
    var edges: [GraphEdge] = []

    init(nodes: [GraphNode], edges: [GraphEdge]) {
        for node in nodes where !self.nodes.contains(where: { kept in kept.id == node.id }) { self.nodes.append(node) }
        let identifiers = Set(self.nodes.map(\.id))
        for edge in edges where edge.source != edge.target && identifiers.contains(edge.source) && identifiers.contains(edge.target) {
            if !self.edges.contains(edge) { self.edges.append(edge) }
        }
    }

    var linkCounts: [String: Int] {
        edges.reduce(into: [:]) { counts, edge in
            counts[edge.source, default: 0] += 1
            counts[edge.target, default: 0] += 1
        }
    }

    private func identifiers(of kind: GraphNode.Kind) -> Set<String> { Set(nodes.filter { node in node.kind == kind }.map(\.id)) }

    var counts: LinkGraph.Counts {
        let tags = identifiers(of: .tag)
        let pairs = Set(edges.filter { edge in !tags.contains(edge.source) && !tags.contains(edge.target) }.map { edge in [edge.source, edge.target].sorted() })
        return LinkGraph.Counts(notes: identifiers(of: .note).count, attachments: identifiers(of: .attachment).count, tags: tags.count,
                                unresolved: identifiers(of: .unresolved).count, links: pairs.count)
    }

    func filtered(by options: GraphFilterOptions) -> GraphByName {
        let search = GraphSearch(options.searchText), tags = identifiers(of: .tag)
        let shown = nodes.filter { node in
            switch node.kind {
            case .tag: return options.showsTags
            case .unresolved: return !options.showsExistingFilesOnly
            case .attachment where !options.showsAttachments: return false
            case .note, .attachment:
                let fileTags = edges.filter { edge in edge.source == node.id && tags.contains(edge.target) }.map { edge in GraphSearch.fold(edge.target) }
                return search.matches(path: node.id, tags: fileTags)
            }
        }
        let graph = GraphByName(nodes: shown, edges: edges)
        let linkCounts = graph.linkCounts
        return GraphByName(nodes: graph.nodes.filter { node in
            if linkCounts[node.id] != nil { return true }
            return node.kind != .tag && node.kind != .unresolved && options.showsOrphans
        }, edges: graph.edges)
    }

    func neighborhood(of center: String, options: LocalGraphOptions) -> GraphByName {
        guard nodes.contains(where: { node in node.id == center }) else { return GraphByName(nodes: [], edges: []) }
        var reached: Set<String> = [center], followed: Set<GraphEdge> = [], frontier: Set<String> = [center]
        for _ in 0..<options.depth {
            var next: Set<String> = []
            for edge in edges {
                if options.followsOutgoingLinks, frontier.contains(edge.source) {
                    followed.insert(edge)
                    next.insert(edge.target)
                }
                if options.followsIncomingLinks, frontier.contains(edge.target) {
                    followed.insert(edge)
                    next.insert(edge.source)
                }
            }
            frontier = next.subtracting(reached)
            reached.formUnion(next)
        }
        return GraphByName(nodes: nodes.filter { node in reached.contains(node.id) },
                           edges: edges.filter { edge in options.showsNeighborLinks || followed.contains(edge) })
    }
}
