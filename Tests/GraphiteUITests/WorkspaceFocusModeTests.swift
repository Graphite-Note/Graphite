/**
 * File: WorkspaceFocusModeTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Focus mode hides and restores the panels, and where a document's Write, Undo and Redo go as the
 *              documents area narrows on the iPad and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 28/12/2026
 */

import XCTest
import SwiftUI
@testable import GraphiteUI

final class WorkspaceFocusModeTests: XCTestCase {
    func testFocusRestoresEachPreviousPanelArrangement() {
        for originalVisibility in [NavigationSplitViewVisibility.automatic, .all, .detailOnly] {
            for originalInspector in [false, true] {
                var focusMode = WorkspaceFocusMode()
                var columnVisibility = originalVisibility
                var showsInspector = originalInspector
                focusMode.enter(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
                XCTAssertTrue(focusMode.isActive)
                XCTAssertEqual(columnVisibility, .detailOnly)
                XCTAssertFalse(showsInspector)
                // A repeated request must not replace the saved layout with the hidden layout.
                focusMode.enter(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
                focusMode.leave(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
                XCTAssertFalse(focusMode.isActive)
                XCTAssertEqual(columnVisibility, originalVisibility)
                XCTAssertEqual(showsInspector, originalInspector)
            }
        }
    }

    /// Write, Undo and Redo leave a wide window's toolbar before iPadOS would hide them in
    /// its overflow menu; a compact width keeps them in its navigation bar, which holds
    /// nothing else.
    func testDocumentControlsMoveBelowTheToolbarWhenTheDocumentsAreaIsNarrow() {
        let threshold = DocumentToolbarLayout.minimumDetailWidthForToolbarControls
        XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: 1_376, horizontalSizeClass: .compact, toolbar: .iPad), "A compact width keeps them in the navigation bar")
        XCTAssertTrue(DocumentToolbarLayout.usesControlRow(detailWidth: 1_032, horizontalSizeClass: .regular, toolbar: .iPad), "iPad portrait")
        XCTAssertTrue(DocumentToolbarLayout.usesControlRow(detailWidth: threshold - 1, horizontalSizeClass: .regular, toolbar: .iPad))
        XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: threshold, horizontalSizeClass: .regular, toolbar: .iPad))
        XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: 1_376, horizontalSizeClass: .regular, toolbar: .iPad), "iPad landscape without the sidebar")
        XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: nil, horizontalSizeClass: .regular, toolbar: .iPad), "Not measured yet")
    }

    /// The window's toolbar serves only the side in use, so in an iPad's split each side has its controls in a bar of its
    /// own at any width (issue #403).
    func testEachSideOfAnIPadsSplitHasItsOwnControls() {
        XCTAssertTrue(DocumentToolbarLayout.usesControlRow(detailWidth: 1_376, horizontalSizeClass: .regular, showsBothSides: true, toolbar: .iPad))
        XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: 1_376, horizontalSizeClass: .compact, showsBothSides: true, toolbar: .iPad))
        XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: 1_376, horizontalSizeClass: .regular, showsBothSides: true, toolbar: .mac))
    }

    /// The pages button goes with the pen, so it is on each side too; a phone's bar has no room for it.
    @MainActor func testThePagesButtonIsBesideThePenOnTheIPad() {
        XCTAssertTrue(PDFPagesListButton.isBesidePen(usesDocumentControlRow: true, on: .pad))
        XCTAssertFalse(PDFPagesListButton.isBesidePen(usesDocumentControlRow: false, on: .pad))
        XCTAssertFalse(PDFPagesListButton.isBesidePen(usesDocumentControlRow: true, on: .phone))
    }

    /// On a side of an 11-inch iPad's split the tools' row has no room for the page number, and the tab bar above it has.
    func testThePageNumberOfANarrowSideIsInItsTabBar() {
        func place(sideWidth: CGFloat?, usesControlRow: Bool = true, showsTabBar: Bool = true, on device: SettingsDevice = .pad) -> DocumentToolbarLayout.PageNumberPlace {
            DocumentToolbarLayout.pageNumberPlace(usesControlRow: usesControlRow, showsTabBar: showsTabBar, sideWidth: sideWidth, on: device)
        }
        XCTAssertEqual(place(sideWidth: 411), .tabBar, "Half of an 11-inch iPad upright")
        XCTAssertEqual(place(sideWidth: 411, showsTabBar: false), .moreMenu, "Focus hides the tab bar")
        XCTAssertEqual(place(sideWidth: 510), .withControls, "Half of a 13-inch iPad upright, whose tab bar holds the controls")
        XCTAssertEqual(place(sideWidth: nil), .withControls, "Not measured yet")
        XCTAssertEqual(place(sideWidth: 411, usesControlRow: false), .withControls)
        XCTAssertEqual(place(sideWidth: 330, on: .phone), .withControls)
        // A side keeps the band of its width, which gives the same answer.
        for width in stride(from: CGFloat(300), through: 700, by: 10) {
            XCTAssertEqual(place(sideWidth: DocumentToolbarLayout.widthBand(of: width)), place(sideWidth: width))
        }
    }

    /// The Mac's toolbar has no Undo and Redo and holds Write whole in a narrower documents area, so the right sidebar
    /// beside a note in a window of 1,440 points no longer moves Write out of it.
    func testTheMacsToolbarKeepsWriteInANarrowerDocumentsArea() {
        XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: 840, horizontalSizeClass: .regular, toolbar: .mac), "1,440 points with both sidebars")
        XCTAssertTrue(DocumentToolbarLayout.usesControlRow(detailWidth: 840, horizontalSizeClass: .regular, toolbar: .iPad))
        XCTAssertTrue(DocumentToolbarLayout.usesControlRow(detailWidth: 520, horizontalSizeClass: .regular, toolbar: .mac), "Where Write went to the overflow menu")
        #if os(macOS)
        XCTAssertEqual(DocumentToolbarLayout.Toolbar.current, .mac)
        #endif
    }

    func testLeavingInactiveFocusDoesNotChangePanels() {
        var focusMode = WorkspaceFocusMode()
        var columnVisibility = NavigationSplitViewVisibility.all
        var showsInspector = true
        focusMode.leave(columnVisibility: &columnVisibility, showsInspector: &showsInspector)
        XCTAssertEqual(columnVisibility, .all)
        XCTAssertTrue(showsInspector)
    }
}
