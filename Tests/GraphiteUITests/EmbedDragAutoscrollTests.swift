/**
 * File: EmbedDragAutoscrollTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: How fast the note scrolls while a lifted embed is held near the editor's top or
 *              bottom edge: not at all away from the edges, faster the closer to an edge.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 06/12/2026
 */

import XCTest
@testable import GraphiteUI

final class EmbedDragAutoscrollTests: XCTestCase {
    func testTheNoteStaysStillAwayFromTheEdges() {
        XCTAssertEqual(EmbedDragAutoscroll.speed(distanceFromTop: 300, distanceFromBottom: 300), 0)
        XCTAssertEqual(EmbedDragAutoscroll.speed(distanceFromTop: EmbedDragAutoscroll.edgeZone, distanceFromBottom: 500), 0)
    }

    func testNearTheTopItScrollsUpAndNearTheBottomDown() {
        XCTAssertLessThan(EmbedDragAutoscroll.speed(distanceFromTop: 10, distanceFromBottom: 600), 0)
        XCTAssertGreaterThan(EmbedDragAutoscroll.speed(distanceFromTop: 600, distanceFromBottom: 10), 0)
    }

    func testItGrowsTowardTheEdgeAndRacesAtOrBeyondIt() {
        let creeping = EmbedDragAutoscroll.speed(distanceFromTop: 600, distanceFromBottom: 60)
        let faster = EmbedDragAutoscroll.speed(distanceFromTop: 600, distanceFromBottom: 20)
        XCTAssertGreaterThan(faster, creeping)
        XCTAssertEqual(EmbedDragAutoscroll.speed(distanceFromTop: 600, distanceFromBottom: 0), EmbedDragAutoscroll.fastestSpeed)
        // A finger over a bar above the text is past the edge: as fast as at the edge, not faster.
        XCTAssertEqual(EmbedDragAutoscroll.speed(distanceFromTop: -40, distanceFromBottom: 900), -EmbedDragAutoscroll.fastestSpeed)
    }
}
