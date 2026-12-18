/**
 * File: LocalGraphTests.swift
 * ---------------------------
 * Layer: Tests
 * Description: A note's local graph: depth, link directions, neighbor links and filters,
 *              and the direct-links-first path giving the whole-vault filter's answer.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 18/12/2026
 */

import XCTest
@testable import GraphiteCore

final class LocalGraphTests: XCTestCase {
    private let graph = LinkGraph(nodes: [
        GraphNode(id: "A", kind: .note), GraphNode(id: "B", kind: .note),
        GraphNode(id: "C", kind: .note), GraphNode(id: "Picture", kind: .attachment),
        GraphNode(id: "#course", kind: .tag), GraphNode(id: "Missing", kind: .unresolved),
        GraphNode(id: "Alone", kind: .note)
    ], edges: [
        GraphEdge(source: "B", target: "A"), GraphEdge(source: "A", target: "B"),
        GraphEdge(source: "C", target: "A"), GraphEdge(source: "C", target: "B"),
        GraphEdge(source: "A", target: "#course"), GraphEdge(source: "A", target: "Picture"),
        GraphEdge(source: "B", target: "Picture"), GraphEdge(source: "A", target: "Missing"),
        GraphEdge(source: "B", target: "#course")
    ])

    func testOneHopPreservesOrderedNodesAndEdgesForEverySidebarSwitchCombination() {
        for visibility in 0..<8 {
            let filters = GraphFilterOptions(showsTags: visibility & 1 != 0, showsAttachments: visibility & 2 != 0,
                                             showsExistingFilesOnly: visibility & 4 != 0)
            for direction in 0..<8 {
                let options = LocalGraphOptions(depth: 1, followsIncomingLinks: direction & 1 != 0,
                                                followsOutgoingLinks: direction & 2 != 0, showsNeighborLinks: direction & 4 != 0)
                checkAgainstWholeGraph(filters: filters, options: options)
            }
        }
    }

    func testDeeperPathsFilteredCentersOrphansAndSearchUseTheSameSemantics() {
        for depth in [0, 1, 2, 3] {
            for filters in [GraphFilterOptions(), GraphFilterOptions(searchText: "tag:#course"), GraphFilterOptions(showsOrphans: false)] {
                checkAgainstWholeGraph(filters: filters, options: LocalGraphOptions(depth: depth))
            }
        }
    }

    private func checkAgainstWholeGraph(filters: GraphFilterOptions, options: LocalGraphOptions) {
        let filtered = graph.filtered(by: filters)
        for center in graph.nodes.map(\.id) + ["Absent"] {
            let expected = filtered.neighborhood(of: center, options: options)
            XCTAssertEqual(graph.localGraph(of: center, filters: filters, options: options), expected, "\(center), \(filters), \(options)")
        }
    }
}
