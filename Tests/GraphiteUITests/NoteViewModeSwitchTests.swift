/**
 * File: NoteViewModeSwitchTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A note's switch of view mode: what it changed, and the places its views start at, each taken once.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class NoteViewModeSwitchTests: XCTestCase {
    func testASwitchSaysWhatItChangedAndEachStartingPlaceIsTakenOnce() {
        var viewModeSwitch = NoteViewModeSwitch()
        var topLocationAsks = 0
        func readingTop() -> Int? {
            topLocationAsks += 1
            return 1_200
        }
        XCTAssertEqual(viewModeSwitch.switchMode(to: .livePreview, readingTopLocation: readingTop), .unchanged)
        XCTAssertEqual(viewModeSwitch.switchMode(to: .source, readingTopLocation: readingTop), .changedWhileWriting)
        XCTAssertNil(viewModeSwitch.takeReadingStart(editorTopLocation: 40), "No switch to reading yet")
        XCTAssertEqual(viewModeSwitch.switchMode(to: .reading, readingTopLocation: readingTop), .enteredReading)
        XCTAssertEqual(viewModeSwitch.mode, .reading)
        XCTAssertEqual(viewModeSwitch.takeReadingStart(editorTopLocation: 40), .location(40))
        XCTAssertNil(viewModeSwitch.takeReadingStart(editorTopLocation: 40), "Taken once")
        XCTAssertEqual(topLocationAsks, 0, "The reading view's top is asked only on leaving it")
        XCTAssertEqual(viewModeSwitch.switchMode(to: .source, readingTopLocation: readingTop), .leftReading(topLocation: 1_200))
        XCTAssertEqual(viewModeSwitch.takeEditingStart(), .location(1_200))
        XCTAssertNil(viewModeSwitch.takeEditingStart(), "Taken once")
    }

    /// The view left hands what it showed to the view shown next, once. A switch between Live Preview and Source, which
    /// is one editor, hands nothing over.
    func testTheTextShownIsHandedToTheNextViewOnce() {
        var viewModeSwitch = NoteViewModeSwitch()
        let editorText = NoteViewSwitchSnapshot(spans: [NoteViewSpan(location: 300, top: -4, bottom: 40)], visibleHeight: 700, isAtTop: false)
        let readingText = NoteViewSwitchSnapshot(spans: [NoteViewSpan(location: 900, top: 12, bottom: 80)], visibleHeight: 700, isAtTop: false)
        var shownTextAsks = 0
        _ = viewModeSwitch.switchMode(to: .source, readingTopLocation: { nil }) {
            shownTextAsks += 1
            return editorText
        }
        XCTAssertEqual(shownTextAsks, 0, "Live Preview to Source keeps one editor")
        _ = viewModeSwitch.switchMode(to: .reading, readingTopLocation: { nil }) { editorText }
        XCTAssertEqual(viewModeSwitch.takeReadingStart(editorTopLocation: 300), .shownText(editorText))
        XCTAssertNil(viewModeSwitch.takeReadingStart(editorTopLocation: 300))
        _ = viewModeSwitch.switchMode(to: .livePreview, readingTopLocation: { 900 }) { readingText }
        XCTAssertEqual(viewModeSwitch.takeEditingStart(), .shownText(readingText))
        XCTAssertNil(viewModeSwitch.takeEditingStart())
    }

    /// A note reopened where it was left starts the reading view at the line, not at a text shown by an earlier switch.
    func testReopeningAtAPlaceDropsTheTextShownBefore() {
        var viewModeSwitch = NoteViewModeSwitch()
        let editorText = NoteViewSwitchSnapshot(spans: [NoteViewSpan(location: 300, top: 0, bottom: 40)], visibleHeight: 700, isAtTop: false)
        _ = viewModeSwitch.switchMode(to: .reading, readingTopLocation: { nil }) { editorText }
        viewModeSwitch.startsReadingWhereEditorWas(true)
        XCTAssertEqual(viewModeSwitch.takeReadingStart(editorTopLocation: 500), .location(500))
    }

    func testLeavingTheReadingViewAtItsTopStartsTheEditorAtTheNotesStart() {
        var viewModeSwitch = NoteViewModeSwitch()
        _ = viewModeSwitch.switchMode(to: .reading) { nil }
        XCTAssertEqual(viewModeSwitch.switchMode(to: .livePreview) { nil }, .leftReading(topLocation: nil))
        XCTAssertEqual(viewModeSwitch.takeEditingStart(), .location(0))
    }

    /// Going back to a view that never left the screen leaves it where it is: no place taken for the other view is left
    /// for it, nor for the next switch.
    func testGoingBackToTheViewStillShownStartsItNowhereElse() {
        let shown = NoteViewSwitchSnapshot(spans: [NoteViewSpan(location: 300, top: -4, bottom: 40)], visibleHeight: 700, isAtTop: false)
        var viewModeSwitch = NoteViewModeSwitch()
        _ = viewModeSwitch.switchMode(to: .reading, readingTopLocation: { nil }) { shown }
        XCTAssertEqual(viewModeSwitch.returnToShownView(.livePreview), .returnedToShownView)
        XCTAssertEqual(viewModeSwitch.mode, .livePreview)
        XCTAssertNil(viewModeSwitch.takeReadingStart(editorTopLocation: 40))
        XCTAssertNil(viewModeSwitch.takeEditingStart())
        _ = viewModeSwitch.switchMode(to: .reading, readingTopLocation: { nil })
        _ = viewModeSwitch.takeReadingStart(editorTopLocation: 40)
        _ = viewModeSwitch.switchMode(to: .livePreview, readingTopLocation: { 900 }) { shown }
        XCTAssertEqual(viewModeSwitch.returnToShownView(.reading), .returnedToShownView)
        XCTAssertNil(viewModeSwitch.takeEditingStart())
        XCTAssertFalse(viewModeSwitch.readingStartsAtShownText)
    }
}
