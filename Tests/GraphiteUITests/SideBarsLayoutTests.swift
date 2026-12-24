/**
 * File: SideBarsLayoutTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: What gives up its row where the system stands the bars on the side, as on iPhone Duo.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

final class SideBarsLayoutTests: XCTestCase {
    /// The open Duo in landscape beside its sidebar, and half open, where the documents are narrower still.
    func testUndoAndRedoTakeNoRowBesideASideBar() {
        for detailWidth: CGFloat in [631, 475, 380] {
            XCTAssertTrue(DocumentToolbarLayout.usesControlRow(detailWidth: detailWidth, horizontalSizeClass: .regular, toolbar: .iPad),
                          "\(detailWidth) points with the bars at the top")
            XCTAssertFalse(DocumentToolbarLayout.usesControlRow(detailWidth: detailWidth, horizontalSizeClass: .regular, barsStandOnSide: true, toolbar: .iPad),
                           "\(detailWidth) points with the bars on the side")
        }
    }

    func testOneTabHasNoRowWhereTheBarsStandOnTheSide() {
        func isShown(tabs: Int, split: Bool = false, library: Bool = false, barsStandOnSide: Bool = true) -> Bool {
            TabBarVisibility.isShown(on: .phone, tabCount: tabs, isSplit: split, isStacked: false, showsLibraryHome: library,
                                     holdsDocumentControls: false, barsStandOnSide: barsStandOnSide)
        }
        XCTAssertFalse(isShown(tabs: 1))
        XCTAssertTrue(isShown(tabs: 2))
        XCTAssertTrue(isShown(tabs: 1, split: true), "Each side of a split keeps its row, with Close This Side.")
        XCTAssertTrue(isShown(tabs: 1, library: true), "Library mode's home button is in the row.")
        XCTAssertTrue(isShown(tabs: 1, barsStandOnSide: false), "The Duo open and upright, as on an iPad.")
    }

    /// The value is the system's: nil on a Mac, whose bars are at the top.
    func testNoViewIsToldOfASideWithoutTheSystemsWord() {
        XCTAssertNil(EnvironmentValues().sideBarsEdge)
    }

    /// The tabs' commands come and go in ••• with the row of tabs, so the menu must be made again when they do.
    func testTheMoreMenuFollowsTheTabsCommands() {
        func actions(tabs: WorkspaceTabCommands?) -> WorkspaceMoreMenuActions {
            WorkspaceMoreMenuActions(showQuickSwitcher: {}, showCommandPalette: {}, toggleFocusMode: {}, tabs: tabs)
        }
        let commands = WorkspaceTabCommands(openNewTab: {}, splitRight: {}, showAllTabs: {})
        XCTAssertEqual(actions(tabs: nil), actions(tabs: nil))
        XCTAssertEqual(actions(tabs: commands), actions(tabs: commands))
        XCTAssertNotEqual(actions(tabs: nil), actions(tabs: commands))
    }
}
