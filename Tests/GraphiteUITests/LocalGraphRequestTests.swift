/**
 * File: LocalGraphRequestTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The local graph panel's requests: which earlier answer may stay on screen while
 *              the next is worked out, and that the answer is the note's filtered neighborhood.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class LocalGraphRequestTests: XCTestCase {
    private let vault = UUID()

    private func request(vault: UUID?, version: Int = 1, center: String = "A.md", depth: Int = 1,
                         showsTags: Bool = true) -> LocalGraphRequest {
        LocalGraphRequest(structure: VaultStructureKey(vaultIdentifier: vault, index: nil, structureVersion: version),
                          center: center, filters: GraphFilterOptions(showsTags: showsTags),
                          options: LocalGraphOptions(depth: depth))
    }

    /// Another note, filter, depth or version of the same vault keeps the last graph on
    /// screen, so the canvas keeps its places instead of a spinner replacing it.
    func testAnAnswerOfTheSameVaultStandsInForTheNextRequest() {
        let shown = request(vault: vault)
        XCTAssertTrue(shown.canStandIn(for: request(vault: vault, center: "B.md")))
        XCTAssertTrue(shown.canStandIn(for: request(vault: vault, showsTags: false)))
        XCTAssertTrue(shown.canStandIn(for: request(vault: vault, depth: 2)))
        XCTAssertTrue(shown.canStandIn(for: request(vault: vault, version: 2)))
    }

    func testAnotherVaultsGraphNeverStandsIn() {
        XCTAssertFalse(request(vault: vault).canStandIn(for: request(vault: UUID())))
        XCTAssertFalse(request(vault: vault).canStandIn(for: request(vault: nil)))
    }

    func testTheAnswerIsTheNotesFilteredNeighborhood() async {
        let graph = LinkGraph(nodes: [GraphNode(id: "A.md", kind: .note),
                                      GraphNode(id: "B.md", kind: .note),
                                      GraphNode(id: "C.md", kind: .note),
                                      GraphNode(id: "#exam", kind: .tag)],
                              edges: [GraphEdge(source: "A.md", target: "B.md"),
                                      GraphEdge(source: "B.md", target: "C.md"),
                                      GraphEdge(source: "A.md", target: "#exam")])
        for showsTags in [true, false] {
            let asked = request(vault: vault, showsTags: showsTags)
            let answer = await asked.neighborhood(in: graph)
            XCTAssertEqual(answer, graph.filtered(by: asked.filters).neighborhood(of: "A.md", options: asked.options))
            XCTAssertEqual(answer.nodes.contains { node in node.id == "#exam" }, showsTags)
            XCTAssertFalse(answer.nodes.contains { node in node.id == "C.md" })
        }
    }
}
