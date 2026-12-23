import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// What the graph's model shows first: a graph laid out from nothing once calm, a graph with
/// known places at those places.
@MainActor
final class GraphCanvasModelTests: XCTestCase {
    /// A chain of 40 notes with a branch every fifth note.
    private let graph: LinkGraph = {
        let names = (0..<40).map { number in "Note \(number).md" }
        let edges = (1..<40).map { number in GraphEdge(source: names[number], target: names[number % 5 == 0 ? 0 : number - 1]) }
        return LinkGraph(nodes: names.map { name in GraphNode(id: name, kind: .note) }, edges: edges)
    }()

    func testAGraphLaidOutFromNothingIsFirstShownCalm() async {
        let model = GraphCanvasModel()
        defer { model.stop() }
        await model.load(graph, forces: GraphLayout.Forces(), previousPositions: [:], groupIndexByIdentifier: [:])

        var calmed = GraphLayout(graph: graph)
        calmed.calm()
        XCTAssertEqual(model.positions, calmed.positions, "The first positions shown are the calmed layout's, not the spiral it starts from.")
        XCTAssertNotEqual(model.positions, GraphLayout(graph: graph).positions)
        XCTAssertFalse(model.isCalming)
    }

    func testAGraphWithKnownPlacesIsShownThereAtOnce() async {
        var settled = GraphLayout(graph: graph)
        settled.settle()
        let model = GraphCanvasModel()
        defer { model.stop() }
        await model.load(graph, forces: GraphLayout.Forces(), previousPositions: settled.positionsByIdentifier, groupIndexByIdentifier: [:])

        XCTAssertEqual(model.positions, settled.positions, "Where the person left the nodes, before any step.")
        XCTAssertEqual(model.positionsByIdentifier, settled.positionsByIdentifier)
    }

    func testAnotherGraphIsNotShownWithThePointersOldNode() async {
        let model = GraphCanvasModel()
        defer { model.stop() }
        await model.load(graph, forces: GraphLayout.Forces(), previousPositions: [:], groupIndexByIdentifier: [:])
        model.hoveredIndex = 3

        let smallerGraph = LinkGraph(nodes: Array(graph.nodes.suffix(5)), edges: [])
        await model.load(smallerGraph, forces: GraphLayout.Forces(), previousPositions: [:], groupIndexByIdentifier: [:])
        XCTAssertNil(model.hoveredIndex, "The fourth node is another note now, which the pointer is not on.")
    }

    /// The vault can change, as when a note is saved or synced, while a node is being dragged.
    func testANodeDraggedWhileAnotherGraphIsMadeReadyDoesNotKeepTheOldLayoutGoing() async throws {
        let model = GraphCanvasModel()
        defer { model.stop() }
        await model.load(graph, forces: GraphLayout.Forces(), previousPositions: [:], groupIndexByIdentifier: [:])

        let names = (0..<3_000).map { number in "Note \(number).md" }
        let largerGraph = LinkGraph(nodes: names.map { name in GraphNode(id: name, kind: .note) },
                                    edges: (1..<3_000).map { number in GraphEdge(source: names[number], target: names[number - 1]) })
        let places = Dictionary(uniqueKeysWithValues: names.enumerated().map { number, name in
            (name, SIMD2(Double(number % 60) * 40, Double(number / 60) * 40))
        })
        let load = Task {
            await model.load(largerGraph, forces: GraphLayout.Forces(), previousPositions: places, groupIndexByIdentifier: [:])
        }
        while model.graph.nodes.count == graph.nodes.count {
            model.pin("Note 3.md", at: SIMD2(100, 100))
            await Task.yield()
        }
        await load.value

        let shownPlaces = model.positions
        try await waitUntil("a layout moves on") { model.positions != shownPlaces }
        XCTAssertEqual(model.positions.count, largerGraph.nodes.count, "The canvas draws nothing with the places of another graph.")
    }
}
