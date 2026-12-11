/**
 * File: NoteViewSwitchPlacementTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Where the view a note switches to starts: which run on screen is kept still, and how far the incoming
 *              view scrolls to keep it where the outgoing view showed it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import XCTest
@testable import GraphiteCore

final class NoteViewSwitchPlacementTests: XCTestCase {
    private func snapshot(_ spans: [NoteViewSpan], visibleHeight: Double = 600) -> NoteViewSwitchSnapshot {
        NoteViewSwitchSnapshot(spans: spans, visibleHeight: visibleHeight, isAtTop: false)
    }

    func testALineBelowTheTopEdgeKeepsItsDistanceFromTheEdge() throws {
        let outgoing = snapshot([NoteViewSpan(location: 0, top: 40, bottom: 58), NoteViewSpan(location: 20, top: 58, bottom: 76)])
        let incoming = [NoteViewSpan(location: 0, top: 300, bottom: 318), NoteViewSpan(location: 20, top: 318, bottom: 336)]
        // The line at 300 in the incoming view shows at 40 after a scroll of 260.
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: incoming)), 260, accuracy: 0.001)
    }

    func testAParagraphAcrossTheTopEdgeKeepsThePartAboveTheEdge() throws {
        // A third of a 90 point paragraph above the edge, drawn 60 points tall in the incoming view.
        let outgoing = snapshot([NoteViewSpan(location: 0, top: -30, bottom: 60), NoteViewSpan(location: 50, top: 60, bottom: 78)])
        let incoming = [NoteViewSpan(location: 0, top: 100, bottom: 160), NoteViewSpan(location: 50, top: 160, bottom: 178)]
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: incoming)), 120, accuracy: 0.001)
    }

    func testABaselineShownBelowTheEdgeIsKeptAtTheSameHeight() throws {
        // A heading 34 points tall in Live Preview and 44 in the reading view, its text 26 and 30 points below its top.
        let outgoing = snapshot([NoteViewSpan(location: 0, top: 20, bottom: 54, firstBaseline: 26), NoteViewSpan(location: 12, top: 54, bottom: 72)])
        let incoming = [NoteViewSpan(location: 0, top: 200, bottom: 244, firstBaseline: 30), NoteViewSpan(location: 12, top: 244, bottom: 262)]
        // The baseline at 230 shows at 46, as before.
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: incoming)), 184, accuracy: 0.001)
    }

    func testASliverOfARunUnderTheTopEdgeIsNotKept() throws {
        // Ten points of the first paragraph show: the one after it is read and kept.
        let outgoing = snapshot([NoteViewSpan(location: 0, top: -80, bottom: 10), NoteViewSpan(location: 40, top: 10, bottom: 28)])
        let incoming = [NoteViewSpan(location: 0, top: 100, bottom: 200), NoteViewSpan(location: 40, top: 220, bottom: 238)]
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: incoming)), 210, accuracy: 0.001)
    }

    func testAHeadingLineCutByTheEdgeIsNotTheLineRead() {
        // A heading's single line, its baseline 22 points down, 9 points of it above the edge: the line below is read.
        XCTAssertFalse(NoteViewSwitchPlacement.isRead(NoteViewSpan(location: 0, top: -9, bottom: 25, firstBaseline: 22)))
        // Its top few points above the edge: still the line read.
        XCTAssertTrue(NoteViewSwitchPlacement.isRead(NoteViewSpan(location: 0, top: -5, bottom: 25, firstBaseline: 22)))
        // A paragraph whose first line is cut but whose next lines show is read.
        XCTAssertTrue(NoteViewSwitchPlacement.isRead(NoteViewSpan(location: 0, top: -9, bottom: 90, firstBaseline: 15)))
    }

    func testTextIsKeptRatherThanAPictureDrawnAtAnotherSize() throws {
        // A picture at the top, 300 points in Live Preview, one line of its link in Source, then a paragraph.
        let outgoing = snapshot([NoteViewSpan(location: 0, top: 10, bottom: 310, isText: false), NoteViewSpan(location: 30, top: 310, bottom: 328)])
        let incoming = [NoteViewSpan(location: 0, top: 400, bottom: 418), NoteViewSpan(location: 30, top: 418, bottom: 436)]
        // The paragraph at 418 shows at 310.
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: incoming)), 108, accuracy: 0.001)
    }

    func testTextWrappedDifferentlyIsStillKept() throws {
        // A paragraph that wraps to more lines in one view than in the other is still the text read.
        let outgoing = snapshot([NoteViewSpan(location: 0, top: 20, bottom: 176, firstBaseline: 15), NoteViewSpan(location: 300, top: 176, bottom: 194)])
        let incoming = [NoteViewSpan(location: 0, top: 500, bottom: 691, firstBaseline: 14), NoteViewSpan(location: 300, top: 691, bottom: 709)]
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: incoming)), 479, accuracy: 0.001)
    }

    func testRunsJoinSpansUpToTheNextLocationBothViewsKnow() throws {
        // The outgoing view tells of a line the incoming one does not: it belongs to the run before it.
        let outgoing = snapshot([NoteViewSpan(location: 0, top: -40, bottom: 0), NoteViewSpan(location: 10, top: 0, bottom: 40),
                                 NoteViewSpan(location: 20, top: 40, bottom: 58)])
        let incoming = [NoteViewSpan(location: 0, top: 100, bottom: 180), NoteViewSpan(location: 20, top: 180, bottom: 198)]
        // Half of the joined run (80 points) is above the edge: half of the incoming run's 80.
        XCTAssertEqual(try XCTUnwrap(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: incoming)), 140, accuracy: 0.001)
    }

    func testNoRunInCommonGivesNoDistance() {
        let outgoing = snapshot([NoteViewSpan(location: 0, top: 0, bottom: 18)])
        XCTAssertNil(NoteViewSwitchPlacement.scrollDistance(showing: outgoing, incomingSpans: [NoteViewSpan(location: 5, top: 0, bottom: 18)]))
    }
}
