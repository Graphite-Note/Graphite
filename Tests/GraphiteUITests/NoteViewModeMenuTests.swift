/**
 * File: NoteViewModeMenuTests.swift
 * ---------------------------
 * Layer: Tests
 * Description: The View menu's three modes, Reading, Live Preview and Source: their names, their shortcut commands and what each choice does from each mode.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NoteViewModeMenuTests: XCTestCase {
    func testTheViewMenuNamesTheThreeModesAsTheWindowsControlDoes() {
        XCTAssertEqual(NoteViewModeSegment.all.map(\.title), ["Reading", "Live Preview", "Source"])
        XCTAssertEqual(NoteViewModeMenuChoice.command(for: .reading), .toggleReadingView)
        XCTAssertNil(NoteViewModeMenuChoice.command(for: .livePreview))
        XCTAssertEqual(NoteViewModeMenuChoice.command(for: .source), .toggleSourceMode)
        XCTAssertEqual(GraphiteCommand.toggleReadingView.macMenuTitles, ["Reading"])
        XCTAssertEqual(GraphiteCommand.toggleSourceMode.macMenuTitles, ["Source"])
    }

    func testChoosingAModeInTheViewMenu() {
        typealias Choice = NoteViewModeMenuChoice
        XCTAssertEqual(Choice.resulting(from: .livePreview, choosing: .reading, editingMode: .livePreview), .reading)
        XCTAssertEqual(Choice.resulting(from: .source, choosing: .reading, editingMode: .source), .reading)
        XCTAssertEqual(Choice.resulting(from: .reading, choosing: .reading, editingMode: .source), .source, "⌘E returns to the editing mode")
        XCTAssertEqual(Choice.resulting(from: .reading, choosing: .reading, editingMode: .livePreview), .livePreview)
        XCTAssertEqual(Choice.resulting(from: .reading, choosing: .livePreview, editingMode: .source), .livePreview)
        XCTAssertEqual(Choice.resulting(from: .source, choosing: .livePreview, editingMode: .source), .livePreview)
        XCTAssertEqual(Choice.resulting(from: .livePreview, choosing: .source, editingMode: .livePreview), .source)
        XCTAssertEqual(Choice.resulting(from: .reading, choosing: .source, editingMode: .livePreview), .source, "From Reading too")
        XCTAssertEqual(Choice.resulting(from: .source, choosing: .source, editingMode: .source), .livePreview, "The shortcut toggles")
    }
}
