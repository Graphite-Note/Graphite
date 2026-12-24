/**
 * File: DocumentWidthBandTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The documents area keeps its width as a band (DocumentToolbarLayout.widthBand): every rule that reads the
 *              width answers the same for the band, and a sidebar's slide across a window changes the band a few times
 *              instead of at every frame.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import XCTest
import SwiftUI
@testable import GraphiteUI

/// Seen 2026-12-12 in a Debug build of the Mac app: hiding or showing the sidebar stalled 42 to 108 ms and every frame
/// of its slide was late, as the panes stored the documents area's width at every frame and SwiftUI updated the panes,
/// their tab bars and their documents each time.
final class DocumentWidthBandTests: XCTestCase {
    /// Every width a window's documents area or one of its sides can take, by half points.
    private let widths: [CGFloat] = stride(from: 0, through: 2_000, by: 0.5).map { width in CGFloat(width) }

    func testEveryRuleGivesTheSameAnswerForTheBandAsForTheWidth() {
        for width in widths {
            let band = DocumentToolbarLayout.widthBand(of: width)
            XCTAssertLessThanOrEqual(band, width)
            for toolbar in [DocumentToolbarLayout.Toolbar.iPad, .mac] {
                XCTAssertEqual(DocumentToolbarLayout.usesControlRow(detailWidth: band, horizontalSizeClass: .regular, toolbar: toolbar),
                               DocumentToolbarLayout.usesControlRow(detailWidth: width, horizontalSizeClass: .regular, toolbar: toolbar),
                               "Write, Undo and Redo at \(width) points")
            }
            XCTAssertEqual(DocumentToolbarLayout.foldsSecondaryActions(detailWidth: band, horizontalSizeClass: .regular),
                           DocumentToolbarLayout.foldsSecondaryActions(detailWidth: width, horizontalSizeClass: .regular))
            for sidebarIsBeside in [true, false] {
                XCTAssertEqual(DocumentToolbarLayout.foldsFindAndPages(detailWidth: band, horizontalSizeClass: .regular, sidebarIsBeside: sidebarIsBeside),
                               DocumentToolbarLayout.foldsFindAndPages(detailWidth: width, horizontalSizeClass: .regular, sidebarIsBeside: sidebarIsBeside))
            }
            for device in [SettingsDevice.pad, .phone, .mac] {
                XCTAssertEqual(DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: band, on: device),
                               DocumentToolbarLayout.showsControlsInTabBar(usesControlRow: true, showsTabBar: true, tabBarWidth: width, on: device))
            }
        }
    }

    /// A sidebar of about 260 points sliding away in a window of 1,512 points: the documents area grows from 1,252 to
    /// 1,512 at every frame, and its band does not change once.
    func testASidebarsSlideChangesTheBandOnlyWhereARuleChanges() {
        let slide = stride(from: 1_252, through: 1_512, by: 2).map { width in DocumentToolbarLayout.widthBand(of: CGFloat(width)) }
        XCTAssertEqual(Set(slide).count, 1)
        let everyWidth = Set(widths.map(DocumentToolbarLayout.widthBand(of:)))
        XCTAssertLessThanOrEqual(everyWidth.count, 8, "A band per rule's width, and none below the narrowest")
    }
}
