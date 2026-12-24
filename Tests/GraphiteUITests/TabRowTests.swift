/**
 * File: TabRowTests.swift
 * -----------------------
 * Layer: Tests
 * Description: The row of tabs: a tab's width does not follow its weight, the next tab comes under the pointer that closed
 *              one, the row scrolls only for a tab that no longer fits, a dragged tab's place is marked, and on the Mac a tab is
 *              chosen as the button goes down and closed by the middle button.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import SwiftUI
import XCTest
@testable import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class TabRowGeometryTests: XCTestCase {
    private let first = UUID(), second = UUID(), third = UUID()

    /// Three tabs of 100, 160 and 90 points.
    private func geometry() -> TabRowGeometry {
        let geometry = TabRowGeometry()
        geometry.setExtent(CGRect(x: 8, y: 0, width: 100, height: 32), ofTab: first)
        geometry.setExtent(CGRect(x: 110, y: 0, width: 160, height: 32), ofTab: second)
        geometry.setExtent(CGRect(x: 272, y: 0, width: 90, height: 32), ofTab: third)
        return geometry
    }

    func testTheRowScrollsOnlyForATabThatNoLongerFits() {
        let geometry = geometry()
        XCTAssertFalse(geometry.needsScroll(toShow: second, in: TabRowViewport(offset: 0, width: 300).shownRange))
        XCTAssertTrue(geometry.needsScroll(toShow: second, in: TabRowViewport(offset: 0, width: 260).shownRange), "Its end is cut off.")
        XCTAssertTrue(geometry.needsScroll(toShow: first, in: TabRowViewport(offset: 40, width: 300).shownRange), "Its start is cut off.")
        XCTAssertTrue(geometry.needsScroll(toShow: UUID(), in: TabRowViewport(offset: 0, width: 300).shownRange), "Not laid out yet.")
    }

    func testTheTabAfterAClosedOneTakesItsWidthOnceItIsGone() throws {
        let room = try XCTUnwrap(ClosedTabRoom(closing: first, among: [first, second, third], geometry: geometry()))
        XCTAssertNil(room.heldWidth(ofTab: second, among: [first, second, third]), "A tab that could not be saved is still there.")
        XCTAssertEqual(room.heldWidth(ofTab: second, among: [second, third]), 100)
        XCTAssertNil(room.heldWidth(ofTab: third, among: [second, third]))
        XCTAssertNil(ClosedTabRoom(closing: third, among: [first, second, third], geometry: geometry()), "Nothing comes after the last tab.")
    }

    func testTheInsertionMarkFollowsTheDragWhicheverAreaReportsFirst() {
        var mark = TabInsertionMark()
        mark.dragChanged(over: 0, isTargeted: true)
        XCTAssertEqual(mark.position, 0)
        // The next tab hears of the drag before the one it left does.
        mark.dragChanged(over: 1, isTargeted: true)
        mark.dragChanged(over: 0, isTargeted: false)
        XCTAssertEqual(mark.position, 1)
        mark.dragChanged(over: 1, isTargeted: false)
        XCTAssertNil(mark.position)
    }
}

#if os(macOS)
@MainActor
final class TabItemMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
    }

    private final class Asked {
        var activations = 0
        var closings = 0
    }

    private func face(isActive: Bool, heldWidth: CGFloat? = nil) throws -> NSHostingView<TabFace> {
        let tab = WorkspaceTab(path: try VaultPath("Signal processing.md"))
        return NSHostingView(rootView: TabFace(tab: tab, title: "Signal processing", isActive: isActive, maximumWidth: 400, heldWidth: heldWidth))
    }

    func testChoosingATabDoesNotChangeItsWidth() throws {
        XCTAssertEqual(try face(isActive: true).fittingSize.width, try face(isActive: false).fittingSize.width, accuracy: 0.01)
    }

    func testATabHoldsTheWidthOfTheOneClosedBeforeIt() throws {
        XCTAssertEqual(try face(isActive: true, heldWidth: 97).fittingSize.width, 97, accuracy: 0.5)
    }

    private func showTab(_ asked: Asked) throws -> NSView {
        let tab = WorkspaceTab(path: try VaultPath("Lecture.md"))
        let item = TabItem(tab: tab, title: "Lecture", isActive: false, marksFocus: false, position: 0, count: 2,
                           activate: { asked.activations += 1 }, close: { asked.closings += 1 })
            .draggable("Lecture")
        let hosting = NSHostingView(rootView: item.frame(width: 200, height: 40))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        windows.append(window)
        hosting.layoutSubtreeIfNeeded()
        return hosting
    }

    private func send(_ type: NSEvent.EventType, to view: NSView) throws {
        let window = try XCTUnwrap(view.window)
        let location = view.convert(CGPoint(x: view.bounds.midX - 20, y: view.bounds.midY), to: nil)
        window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }

    func testATabIsChosenAsTheButtonGoesDownAndOnce() async throws {
        let asked = Asked()
        let view = try showTab(asked)
        try send(.leftMouseDown, to: view)
        try await waitUntil("the tab is chosen before the button is let go") { asked.activations == 1 }
        try send(.leftMouseUp, to: view)
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(asked.activations, 1)
        XCTAssertEqual(asked.closings, 0)
    }

    /// A side of iPhone Duo upright leaves its tabs less than one tab's width beside Undo, Redo and the row's buttons.
    func testATabIsNoWiderThanItsRow() {
        XCTAssertEqual(TabRowGeometry.maximumTabWidth(inRowOfWidth: 600, inset: 8), 220)
        XCTAssertEqual(TabRowGeometry.maximumTabWidth(inRowOfWidth: 140, inset: 8), 124, "The whole tab shows, its title shortened.")
        XCTAssertEqual(TabRowGeometry.maximumTabWidth(inRowOfWidth: 60, inset: 8), 88, "Never narrower than its close button and the start of its title.")
        XCTAssertEqual(TabRowGeometry.maximumTabWidth(inRowOfWidth: 0, inset: 8), 220, "Before the row is laid out.")
    }

    /// A press of the middle button, as AppKit gives it to the view under the pointer.
    func testTheMiddleButtonClosesATabAndTheOthersPassThrough() throws {
        var closings = 0
        let view = TabMiddleClickView(frame: CGRect(x: 0, y: 0, width: 100, height: 30))
        view.action = { closings += 1 }
        let press = try middleClick(.otherMouseDown, at: CGPoint(x: 50, y: 15))
        view.currentEvent = { press }
        XCTAssertTrue(view.hitTest(CGPoint(x: 50, y: 15)) === view)
        view.otherMouseDown(with: press)
        view.otherMouseUp(with: try middleClick(.otherMouseUp, at: CGPoint(x: 50, y: 15)))
        XCTAssertEqual(closings, 1)
        view.otherMouseUp(with: try middleClick(.otherMouseUp, at: CGPoint(x: 150, y: 15)))
        XCTAssertEqual(closings, 1, "Let go beside the tab.")

        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                     eventNumber: 0, clickCount: 1, pressure: 1))
        view.currentEvent = { click }
        XCTAssertNil(view.hitTest(CGPoint(x: 50, y: 15)), "A click goes to the tab.")
    }

    private func middleClick(_ type: CGEventType, at place: CGPoint) throws -> NSEvent {
        // Without a window, AppKit reads the place from the top of the main screen.
        let screenHeight = CGDisplayBounds(CGMainDisplayID()).height
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: place.x, y: screenHeight - place.y),
                                          mouseButton: .center))
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }
}
#endif
