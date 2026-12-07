/**
 * File: PencilArcPaletteLayoutTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The squeeze palette's arcs around Apple Pencil's tip: away from the hand, on circles around the tip,
 *              without overlapping, inside the window near its edges and corners, and taking touches only on items.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import XCTest
import CoreGraphics
@testable import GraphiteUI

final class PencilArcPaletteLayoutTests: XCTestCase {
    /// An 11-inch iPad upright, in points.
    private let window = CGRect(x: 0, y: 0, width: 834, height: 1194)
    /// Four inks, the eraser, the lasso and the laser; three sizes, seven colors, Undo and Redo.
    private let ringItemCounts = [7, 12]

    private func assertFitsAndKeepsItsArcs(_ layout: PencilArcPaletteLayout, in bounds: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let room = bounds.insetBy(dx: PencilArcPaletteLayout.edgeMargin - 0.01, dy: PencilArcPaletteLayout.edgeMargin - 0.01)
        XCTAssertEqual(layout.itemCenters.map(\.count), ringItemCounts, file: file, line: line)
        for frame in layout.itemFrames { XCTAssertTrue(room.contains(frame), "\(frame) is outside the window", file: file, line: line) }
        // Each arc's items are on a circle around the tip, the outer one farther out.
        let radii = layout.itemCenters.map { ring in ring.map { center in hypot(center.x - layout.center.x, center.y - layout.center.y) } }
        for ring in radii { for radius in ring { XCTAssertEqual(radius, ring[0], accuracy: 0.01, file: file, line: line) } }
        XCTAssertGreaterThan(radii[1][0], radii[0][0] + PencilArcPaletteLayout.itemSide, file: file, line: line)
        // No two items overlap.
        let centers = Array(layout.itemCenters.joined())
        for first in centers.indices {
            for second in centers.indices where second > first {
                XCTAssertGreaterThanOrEqual(hypot(centers[first].x - centers[second].x, centers[first].y - centers[second].y),
                                            PencilArcPaletteLayout.itemSide, file: file, line: line)
            }
        }
    }

    /// The middle of the arcs' items, as a direction from the tip.
    private func openingDirection(_ layout: PencilArcPaletteLayout) -> CGVector {
        let centers = Array(layout.itemCenters.joined())
        let sum = centers.reduce(CGVector.zero) { sum, center in CGVector(dx: sum.dx + center.x - layout.center.x, dy: sum.dy + center.y - layout.center.y) }
        return CGVector(dx: sum.dx / CGFloat(centers.count), dy: sum.dy / CGFloat(centers.count))
    }

    func testTheArcsOpenAwayFromTheHandAroundTheTip() {
        let tip = CGPoint(x: 417, y: 600)
        // A right hand, as when nothing says which: the barrel points down and right, the arcs open up and left.
        let rightHand = PencilArcPaletteLayout.layout(ringItemCounts: ringItemCounts, tip: tip, barrelDirection: nil, bounds: window)
        assertFitsAndKeepsItsArcs(rightHand, in: window)
        XCTAssertEqual(rightHand.center, tip)
        XCTAssertLessThan(openingDirection(rightHand).dx, 0)
        XCTAssertLessThan(openingDirection(rightHand).dy, 0)
        // A left hand: the barrel points down and left, the arcs open up and right.
        let leftHand = PencilArcPaletteLayout.layout(ringItemCounts: ringItemCounts, tip: tip, barrelDirection: CGVector(dx: -0.7, dy: 0.7),
                                                     bounds: window)
        assertFitsAndKeepsItsArcs(leftHand, in: window)
        XCTAssertGreaterThan(openingDirection(leftHand).dx, 0)
        XCTAssertLessThan(openingDirection(leftHand).dy, 0)
        // Asked to open downward, as below the tool bar, it does.
        let belowTheBar = PencilArcPaletteLayout.layout(ringItemCounts: ringItemCounts, tip: CGPoint(x: 417, y: 120), barrelDirection: nil,
                                                        preferredOpeningAngle: .pi / 2, bounds: window)
        assertFitsAndKeepsItsArcs(belowTheBar, in: window)
        XCTAssertGreaterThan(openingDirection(belowTheBar).dy, 0)
    }

    func testNearAnEdgeTheArcsTurnToStayInTheWindowAroundTheTip() {
        for tip in [CGPoint(x: 417, y: 40), CGPoint(x: 40, y: 600), CGPoint(x: 794, y: 600), CGPoint(x: 417, y: 1154)] {
            let layout = PencilArcPaletteLayout.layout(ringItemCounts: ringItemCounts, tip: tip, barrelDirection: nil, bounds: window)
            assertFitsAndKeepsItsArcs(layout, in: window)
            XCTAssertEqual(layout.center, tip, "Along an edge at \(tip), the arcs turn rather than move away from the tip.")
        }
        // Along the top edge a right hand's arcs, which would open up and left, open downward.
        let top = PencilArcPaletteLayout.layout(ringItemCounts: ringItemCounts, tip: CGPoint(x: 417, y: 40), barrelDirection: nil, bounds: window)
        XCTAssertGreaterThan(openingDirection(top).dy, 0)
    }

    /// In a corner no half circle around the tip fits: the arcs open away from both edges and move inward only as far
    /// as they must.
    func testInACornerTheArcsOpenAwayFromItAndMoveInOnlyAsFarAsTheyMust() {
        for tip in [CGPoint(x: 40, y: 40), CGPoint(x: 794, y: 40), CGPoint(x: 40, y: 1154), CGPoint(x: 794, y: 1154)] {
            let layout = PencilArcPaletteLayout.layout(ringItemCounts: ringItemCounts, tip: tip, barrelDirection: nil, bounds: window)
            assertFitsAndKeepsItsArcs(layout, in: window)
            XCTAssertLessThan(hypot(layout.center.x - tip.x, layout.center.y - tip.y), 160, "Near the tip at \(tip)")
            let direction = openingDirection(layout)
            XCTAssertEqual(direction.dx > 0, tip.x < window.midX, "Away from the corner at \(tip)")
            XCTAssertEqual(direction.dy > 0, tip.y < window.midY, "Away from the corner at \(tip)")
        }
    }

    func testInAWindowTooSmallForTheArcsAroundTheTipTheyMoveInside() {
        let smallWindow = CGRect(x: 0, y: 0, width: 320, height: 300)
        let layout = PencilArcPaletteLayout.layout(ringItemCounts: [4, 5], tip: CGPoint(x: 10, y: 10), barrelDirection: nil, bounds: smallWindow)
        let room = smallWindow.insetBy(dx: PencilArcPaletteLayout.edgeMargin - 0.01, dy: PencilArcPaletteLayout.edgeMargin - 0.01)
        for frame in layout.itemFrames { XCTAssertTrue(room.contains(frame), "\(frame) is outside the window") }
    }

    func testManyItemsOpenNoWiderThanTheWidestArc() {
        let layout = PencilArcPaletteLayout.layout(ringItemCounts: [9, 14], tip: CGPoint(x: 417, y: 600), barrelDirection: nil, bounds: window)
        for ring in layout.itemCenters {
            let radius = hypot(ring[0].x - layout.center.x, ring[0].y - layout.center.y)
            let openingAngle = CGFloat(ring.count - 1) * (PencilArcPaletteLayout.itemSide + PencilArcPaletteLayout.itemSpacing) / radius
            XCTAssertLessThanOrEqual(openingAngle, PencilArcPaletteLayout.widestArc + 0.001)
        }
    }

    /// Only the items take touches: a stroke at the tip, between the arcs or beyond them goes to the page.
    func testOnlyTheItemsTakeTouches() {
        let tip = CGPoint(x: 417, y: 600)
        let layout = PencilArcPaletteLayout.layout(ringItemCounts: ringItemCounts, tip: tip, barrelDirection: nil, bounds: window)
        for center in layout.itemCenters.joined() { XCTAssertTrue(layout.isOnItem(center)) }
        XCTAssertFalse(layout.isOnItem(tip))
        XCTAssertFalse(layout.isOnItem(CGPoint(x: tip.x + 200, y: tip.y + 200)), "Below and right of the tip, under the hand, is the page.")
    }

    func testABarrelOfNoLengthIsTakenForARightHand() {
        XCTAssertEqual(PencilArcPaletteLayout.openingAngle(awayFrom: .zero), -.pi * 3 / 4, accuracy: 0.0001)
        XCTAssertEqual(PencilArcPaletteLayout.openingAngle(awayFrom: CGVector(dx: CGFloat.nan, dy: 1)), -.pi * 3 / 4, accuracy: 0.0001)
    }
}
