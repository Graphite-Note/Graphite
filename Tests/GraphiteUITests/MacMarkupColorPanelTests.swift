/**
 * File: MacMarkupColorPanelTests.swift
 * ------------------------------------
 * Layer: UI
 * Description: Tests that the Mac's colour panel hands back a colour only when it is the person's choice in the panel,
 *              not when a text view sets the panel's colour to the colour of its text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class MacMarkupColorPanelTests: XCTestCase {
    private func event(in window: NSWindow?, number: Int) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: window?.windowNumber ?? 0,
                           context: nil, eventNumber: number, clickCount: 1, pressure: 0)
    }

    private func sendPanelAction() {
        NSApp.sendAction(NSSelectorFromString("colorChosen:"), to: MacMarkupColorPanel.shared, from: NSColorPanel.shared)
    }

    func testAChoiceInThePanelIsReportedOncePerEvent() {
        let panelEvent = event(in: NSColorPanel.shared, number: 1)
        let colorPanel = MacMarkupColorPanel.shared
        colorPanel.currentEvent = { panelEvent }
        var reported = 0
        colorPanel.open(with: .gray) { _ in reported += 1 }
        sendPanelAction()
        XCTAssertEqual(reported, 1, "A colour picked in the panel is handed back.")
        sendPanelAction()
        XCTAssertEqual(reported, 1, "The edit it makes sets the panel's colour again during the same event: not a second choice.")
        let nextEvent = event(in: NSColorPanel.shared, number: 2)
        colorPanel.currentEvent = { nextEvent }
        sendPanelAction()
        XCTAssertEqual(reported, 2, "The next pick is another event.")
        NSColorPanel.shared.orderOut(nil)
    }

    func testAColourSetWhileTheNoteHandlesAnEventIsNotAChoice() {
        let noteEvent = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 1, windowNumber: 987_654,
                                           context: nil, eventNumber: 3, clickCount: 1, pressure: 0)
        let colorPanel = MacMarkupColorPanel.shared
        colorPanel.currentEvent = { noteEvent }
        var reported = 0
        colorPanel.open(with: .gray) { _ in reported += 1 }
        sendPanelAction()
        XCTAssertEqual(reported, 0, "A click or key in the note makes its text view set the panel's colour: not the person's choice.")
        NSColorPanel.shared.orderOut(nil)
    }
}
#endif
