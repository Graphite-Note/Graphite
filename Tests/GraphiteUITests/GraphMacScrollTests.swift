/**
 * File: GraphMacScrollTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Scrolling over the graph on the Mac: the wheel and ⌘ zoom around the pointer, a trackpad moves the graph,
 *              and a palette over the graph keeps its own scrolls.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class GraphMacScrollTests: XCTestCase {
    private let size = CGSize(width: 800, height: 600)
    private let pointer = CGPoint(x: 200, y: 100)

    private func viewport(afterScrolling deltaY: CGFloat, hasPreciseDeltas: Bool, holdsCommand: Bool) -> GraphViewport {
        var viewport = GraphViewport()
        GraphMacScroll(location: pointer, deltaX: 0, deltaY: deltaY, hasPreciseDeltas: hasPreciseDeltas, holdsCommand: holdsCommand)
            .apply(to: &viewport, in: size)
        return viewport
    }

    func testAMouseWheelZoomsTheGraphAroundThePointer() {
        let start = GraphViewport()
        let nearer = viewport(afterScrolling: 1, hasPreciseDeltas: false, holdsCommand: false)
        XCTAssertGreaterThan(nearer.scale, start.scale, "The wheel turned up zooms in.")
        let underPointer = nearer.screenPoint(start.graphPosition(pointer, in: size), in: size)
        XCTAssertEqual(underPointer.x, pointer.x, accuracy: 0.001)
        XCTAssertEqual(underPointer.y, pointer.y, accuracy: 0.001)
        XCTAssertLessThan(viewport(afterScrolling: -1, hasPreciseDeltas: false, holdsCommand: false).scale, start.scale)
    }

    func testATrackpadMovesTheGraphAndZoomsItWithCommand() {
        let moved = viewport(afterScrolling: -40, hasPreciseDeltas: true, holdsCommand: false)
        XCTAssertEqual(moved, GraphViewport(scale: 1, offset: SIMD2(0, -40)))
        XCTAssertGreaterThan(viewport(afterScrolling: 40, hasPreciseDeltas: true, holdsCommand: true).scale, 1)
    }

    func testAWheelTurnedWithShiftMovesTheGraphSideways() {
        var viewport = GraphViewport()
        GraphMacScroll(location: pointer, deltaX: 2, deltaY: 0, hasPreciseDeltas: false, holdsCommand: false).apply(to: &viewport, in: size)
        XCTAssertEqual(viewport, GraphViewport(scale: 1, offset: SIMD2(2 * CanvasBoardScroll.pointsPerLine, 0)))
    }

    func testOnlyScrollsOverTheGraphAreTaken() throws {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        addTeardownBlock { @MainActor in window.close() }
        let content = NSView(frame: CGRect(origin: .zero, size: size))
        window.contentView = content
        let graph = GraphMacScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        var taken: [GraphMacScroll] = []
        graph.take = { scroll in taken.append(scroll) }
        content.addSubview(graph)

        XCTAssertTrue(graph.takeScroll(GraphScrollEvent(windowPoint: CGPoint(x: 100, y: 550), scrolledWindow: window)))
        XCTAssertEqual(taken.map(\.location), [CGPoint(x: 100, y: 50)], "From the graph's top-left corner.")
        XCTAssertTrue(graph.takeScroll(GraphScrollEvent(windowPoint: CGPoint(x: 600, y: 300), scrolledWindow: window, momentumPhase: .changed)),
                      "The momentum of a scroll over the graph stays the graph's.")
        XCTAssertFalse(graph.takeScroll(GraphScrollEvent(windowPoint: CGPoint(x: 600, y: 300), scrolledWindow: window)), "Beside the graph.")
        XCTAssertFalse(graph.takeScroll(GraphScrollEvent(windowPoint: CGPoint(x: 100, y: 550), scrolledWindow: window, momentumPhase: .changed)),
                       "The momentum of a list beside the graph stays the list's.")
        XCTAssertEqual(taken.count, 2)
        XCTAssertTrue(graph.takeScroll(GraphScrollEvent(windowPoint: CGPoint(x: 100, y: 550), scrolledWindow: window, deltaY: 0)))
        XCTAssertEqual(taken.count, 2, "Fingers resting on the trackpad move nothing.")

        let palette = NSHostingView(rootView: Color.clear.keepsScrollsFromViewsBehind())
        palette.frame = content.bounds
        content.addSubview(palette)
        window.layoutIfNeeded()
        XCTAssertFalse(graph.takeScroll(GraphScrollEvent(windowPoint: CGPoint(x: 100, y: 550), scrolledWindow: window)), "The palette's list scrolls.")
        XCTAssertEqual(taken.count, 2)
    }
}

/// A turn of a mouse's wheel that says which window it is in: one made from a Core Graphics event has none.
private final class GraphScrollEvent: NSEvent {
    private var windowPoint = CGPoint.zero
    private weak var scrolledWindow: NSWindow?
    private var turnedLines: CGFloat = 1
    private var phaseOfMomentum: NSEvent.Phase = []

    convenience init(windowPoint: CGPoint, scrolledWindow: NSWindow, deltaY: CGFloat = 1, momentumPhase: NSEvent.Phase = []) {
        self.init()
        turnedLines = deltaY
        phaseOfMomentum = momentumPhase
        self.windowPoint = windowPoint
        self.scrolledWindow = scrolledWindow
    }

    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { scrolledWindow }
    override var locationInWindow: NSPoint { windowPoint }
    override var scrollingDeltaX: CGFloat { 0 }
    override var scrollingDeltaY: CGFloat { turnedLines }
    override var phase: NSEvent.Phase { [] }
    override var momentumPhase: NSEvent.Phase { phaseOfMomentum }
    override var hasPreciseScrollingDeltas: Bool { false }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
}
#endif
