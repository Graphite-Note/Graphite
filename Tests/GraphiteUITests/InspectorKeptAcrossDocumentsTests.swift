/**
 * File: InspectorKeptAcrossDocumentsTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: The inspector stays asked for while an empty tab or a file other than a note is in front, and comes back
 *              with the next note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
@testable import GraphiteUI

/// Seen 2026-12-14 on the Mac: with the inspector open, a new tab closed it for good, and the note it went back to had none
/// (Docs/Mac-UX-todo.md section 14). Nothing here draws.
@MainActor
final class InspectorKeptAcrossDocumentsTests: XCTestCase {
    func testHidingTheInspectorWhileNoNoteIsInFrontKeepsItAskedFor() {
        XCTAssertTrue(GraphiteRootView.inspectorRequest(afterPresentation: false, showsNote: false, current: true))
        XCTAssertFalse(GraphiteRootView.inspectorRequest(afterPresentation: false, showsNote: false, current: false))
    }

    func testClosingOrOpeningTheInspectorBesideANoteIsARequest() {
        XCTAssertFalse(GraphiteRootView.inspectorRequest(afterPresentation: false, showsNote: true, current: true))
        XCTAssertTrue(GraphiteRootView.inspectorRequest(afterPresentation: true, showsNote: true, current: false))
    }
}
