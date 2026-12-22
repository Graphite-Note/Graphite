import XCTest
import GraphiteCore
@testable import GraphiteUI

/// The graph comes back at the zoom and position it was left at.
final class GraphCanvasPlaceTests: XCTestCase {
    private let leftPlace = GraphCanvasPlace(viewport: GraphViewport(scale: 2.3, offset: SIMD2(-140, 85)), framing: .free, servedCenterRequest: nil)

    func testTheGraphComesBackWhereThePersonLeftIt() {
        XCTAssertEqual(GraphCanvasPlace.starting(from: leftPlace, centerRequest: nil), leftPlace)
    }

    func testWithNothingKeptTheWholeGraphIsFitted() {
        let start = GraphCanvasPlace.starting(from: nil, centerRequest: nil)
        XCTAssertEqual(start.framing, .allNodes)
        XCTAssertEqual(start.viewport, GraphViewport())
    }

    func testANewCenterRequestWinsOverTheKeptPlace() {
        let request = GraphCenterRequest(identifier: "Courses/VLSI/Lab.md")
        let start = GraphCanvasPlace.starting(from: leftPlace, centerRequest: request)
        XCTAssertEqual(start.framing, .node("Courses/VLSI/Lab.md"))
        XCTAssertEqual(start.servedCenterRequest, request)
        XCTAssertEqual(start.viewport, leftPlace.viewport, "It moves from where the view is, rather than from the whole graph.")
    }

    /// A link added in a note beside the graph zoomed the graph out to the whole vault (HUNT-636).
    func testAChangeInTheVaultsFilesLeavesTheViewAndAnotherFilterOrNoteFitsAgain() {
        let vaultIdentifier = UUID()
        func request(structureVersion: Int, center: String, depth: Int) -> LocalGraphRequest {
            LocalGraphRequest(structure: VaultStructureKey(vaultIdentifier: vaultIdentifier, index: nil, structureVersion: structureVersion),
                              center: center, filters: GraphFilterOptions(), options: LocalGraphOptions(depth: depth))
        }
        let shown = request(structureVersion: 1, center: "Lab.md", depth: 1).subject
        XCTAssertEqual(leftPlace.whenTheGraphChanges(from: shown, to: request(structureVersion: 2, center: "Lab.md", depth: 1).subject), leftPlace,
                       "A new link changes the graph, not what the person looks at.")
        for other in [request(structureVersion: 1, center: "Lecture.md", depth: 1), request(structureVersion: 1, center: "Lab.md", depth: 2)] {
            XCTAssertEqual(leftPlace.whenTheGraphChanges(from: shown, to: other.subject).framing, .allNodes)
        }
        let wholeGraph = GraphCanvasSubject(vaultIdentifier: vaultIdentifier, filters: GraphFilterOptions())
        let filtered = GraphCanvasSubject(vaultIdentifier: vaultIdentifier, filters: GraphFilterOptions(searchText: "vlsi"))
        XCTAssertEqual(leftPlace.whenTheGraphChanges(from: wholeGraph, to: filtered).framing, .allNodes)
        XCTAssertEqual(leftPlace.whenTheGraphChanges(from: wholeGraph, to: wholeGraph), leftPlace)
    }

    func testARequestAlreadyFollowedDoesNotCenterAgainWhenTheGraphComesBack() {
        let request = GraphCenterRequest(identifier: "Courses/VLSI/Lab.md")
        var kept = leftPlace
        kept.servedCenterRequest = request
        XCTAssertEqual(GraphCanvasPlace.starting(from: kept, centerRequest: request), kept)
        let again = GraphCanvasPlace.starting(from: kept, centerRequest: GraphCenterRequest(identifier: "Courses/VLSI/Lab.md"))
        XCTAssertEqual(again.framing, .node("Courses/VLSI/Lab.md"), "Asking again for the same note centers again.")
    }
}
