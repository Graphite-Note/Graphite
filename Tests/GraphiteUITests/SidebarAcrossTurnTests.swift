/**
 * File: SidebarAcrossTurnTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Turning the iPad keeps the view the window showed sideways, and upright puts the sidebar away so the
 *              documents keep the window's width (HUNT-311, HUNT-317). In Library mode no turn opens the sidebar.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import XCTest
import SwiftUI
@testable import GraphiteUI

/// The report of 2026-11-04: upright and sideways "it's not the same view". The system's automatic sidebar is
/// beside the documents sideways and hidden upright; a turn now keeps what the window showed. Nothing here draws.
@MainActor
final class SidebarAcrossTurnTests: XCTestCase {
    func testATurnKeepsTheSidebarTheWindowShowed() {
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(keptAcrossTurnOf: .automatic, wasTallerThanWide: false), .all,
                       "Sideways it was beside the documents; upright it stays there")
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(keptAcrossTurnOf: .automatic, wasTallerThanWide: true), .detailOnly,
                       "Upright it was hidden; sideways it stays hidden")
    }

    func testATurnKeepsAChoiceThePersonMade() {
        // `.doubleColumn` compares equal to `.automatic` in SwiftUI, and Graphite never chooses it.
        for visibility in [NavigationSplitViewVisibility.all, .detailOnly] {
            XCTAssertEqual(GraphiteRootView.sidebarVisibility(keptAcrossTurnOf: visibility, wasTallerThanWide: true), visibility)
            XCTAssertEqual(GraphiteRootView.sidebarVisibility(keptAcrossTurnOf: visibility, wasTallerThanWide: false), visibility)
        }
    }

    func testTheSidebarButtonStillShowsAndHidesItAfterATurn() {
        let keptUpright = GraphiteRootView.sidebarVisibility(keptAcrossTurnOf: .automatic, wasTallerThanWide: false)
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(toggling: keptUpright, automaticHidesSidebar: true), .detailOnly)
        let keptSideways = GraphiteRootView.sidebarVisibility(keptAcrossTurnOf: .automatic, wasTallerThanWide: true)
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(toggling: keptSideways, automaticHidesSidebar: false), .all)
    }

    /// HUNT-317: upright the sidebar is put away, as Notes and Files put theirs away, and sideways it comes back as it was.
    func testTurningUprightPutsTheSidebarAwayAndSidewaysBringsItBackAsItWas() {
        let upright = GraphiteRootView.sidebarVisibility(afterTurningUpright: true, from: .automatic, keptSideways: nil, presentation: .list)
        XCTAssertEqual(upright.shown, .detailOnly, "Upright the documents keep the window's width")
        XCTAssertEqual(upright.keptSideways, .all, "Sideways the automatic sidebar was beside the documents")
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(afterTurningUpright: false, from: .detailOnly, keptSideways: upright.keptSideways, presentation: .list).shown, .all)
        let hiddenSideways = GraphiteRootView.sidebarVisibility(afterTurningUpright: true, from: .detailOnly, keptSideways: nil, presentation: .list)
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(afterTurningUpright: false, from: .detailOnly, keptSideways: hiddenSideways.keptSideways, presentation: .list).shown,
                       .detailOnly, "A sidebar hidden sideways stays hidden after a turn upright and back")
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(afterTurningUpright: false, from: .all, keptSideways: .detailOnly, presentation: .list).shown, .all,
                       "A sidebar shown over the documents upright is beside them sideways")
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(afterTurningUpright: false, from: .detailOnly, keptSideways: nil, presentation: .list).shown, .all,
                       "A window opened upright shows its sidebar beside the documents once sideways")
    }

    /// The library is the window's file browser: a sidebar beside it had no button to hide it (seen 2026-12-22).
    func testInLibraryModeNeitherTheFirstShapeNorATurnOpensTheSidebar() {
        for isTallerThanWide in [true, false] {
            for visibility in [NavigationSplitViewVisibility.automatic, .all, .detailOnly] {
                XCTAssertEqual(GraphiteRootView.sidebarVisibility(forFirstShapeTallerThanWide: isTallerThanWide, from: visibility, presentation: .library),
                               .detailOnly, "Also when the split view showed the sidebar by itself while the window opened")
            }
        }
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(forFirstShapeTallerThanWide: false, from: .automatic, presentation: .list), .all,
                       "List mode opens sideways with its sidebar beside the documents")
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(forFirstShapeTallerThanWide: true, from: .automatic, presentation: .list), .detailOnly)
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(afterTurningUpright: false, from: .detailOnly, keptSideways: nil, presentation: .library).shown,
                       .detailOnly, "A window opened upright has no sidebar beside the library once sideways")
        let upright = GraphiteRootView.sidebarVisibility(afterTurningUpright: true, from: .detailOnly, keptSideways: nil, presentation: .library)
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(afterTurningUpright: false, from: upright.shown, keptSideways: upright.keptSideways,
                                                          presentation: .library).shown, .detailOnly)
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(afterTurningUpright: false, from: .all, keptSideways: nil, presentation: .library).shown,
                       .all, "A sidebar a search opened over the library upright stays open sideways")
    }

    func testAWindowIsBuiltWithoutTheSidebarInLibraryModeOnly() {
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(beforeFirstShapeIn: .library), .detailOnly,
                       "The library's window has no sidebar to show for a moment before its shape is known (HUNT-1254)")
        XCTAssertEqual(GraphiteRootView.sidebarVisibility(beforeFirstShapeIn: .list), .automatic)
    }

    /// iPhone Duo's inner display with no vault open: the welcome screen alone, and the file list once a vault opens.
    func testAPhoneShowsItsWelcomeScreenWithoutTheSidebar() {
        XCTAssertEqual(GraphiteRootView.sidebarPresentation(chosen: .list, device: .phone, showsWelcomeScreen: true), .library)
        XCTAssertEqual(GraphiteRootView.sidebarPresentation(chosen: .list, device: .phone, showsWelcomeScreen: false), .list)
        XCTAssertEqual(GraphiteRootView.sidebarPresentation(chosen: .list, device: .pad, showsWelcomeScreen: true), .list)
        XCTAssertEqual(GraphiteRootView.sidebarPresentation(chosen: .library, device: .phone, showsWelcomeScreen: false), .library)
    }
}
