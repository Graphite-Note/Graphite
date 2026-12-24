/**
 * File: WelcomeTourPhoneLayoutTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The iPhone's welcome tour fits the screen's width: the whole tour with its footer, and each page, laid
 *              out at the widths of the iPhones (Display Zoom's 320 points to the largest 440); a short page's picture and a
 *              wide page's two columns, as on iPhone Duo's displays.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

/// Reported from TestFlight on 2026-12-02: on an iPhone every page of the tour was wider than the screen, its title,
/// lines, Skip, Back and Next cut at both sides. The footer's five dots took a fixed 44 points each, so the row needed
/// about 470 points and the tour took that width whatever the screen offered. These tests ask each part how wide it
/// wants to be when offered an iPhone's width, as the screen asks it; the hosted `WelcomeTourPhoneLayoutHostedTests`
/// does the same on iOS at the largest text sizes.
@MainActor
final class WelcomeTourPhoneLayoutTests: XCTestCase {
    private let phoneWidths: [CGFloat] = [320, 375, 393, 402, 430, 440]
    private var phonePages: [WelcomeTourPage] { WelcomeTourPage.pages(for: .phone) }

    private func width<Content: View>(of view: Content, offered width: CGFloat) -> CGFloat {
        let offered = CGSize(width: width, height: 2_000)
        #if os(macOS)
        return NSHostingController(rootView: view).sizeThatFits(in: offered).width
        #else
        return UIHostingController(rootView: view).sizeThatFits(in: offered).width
        #endif
    }

    func testTheTourAndItsFooterFitEveryIPhoneWidthOnTheFirstAndTheLastPage() {
        for width in phoneWidths {
            for firstPage in [phonePages.first, phonePages.last] {
                let tour = WelcomeTour(pages: phonePages, isPhoneLayout: true, firstPage: firstPage)
                XCTAssertLessThanOrEqual(self.width(of: tour, offered: width), width + 0.5, "\(width) points, \(String(describing: firstPage))")
            }
        }
    }

    func testEveryPhonePageFitsEveryIPhoneWidth() {
        for width in phoneWidths {
            for page in phonePages {
                let content = page.content
                let layout = WelcomeTourPhonePageLayout(content: content, picture: content.phonePage?.picture,
                                                        closeTourForVault: page == phonePages.last ? {} : nil)
                    .padding(.horizontal, WelcomeTourPhonePageLayout.sideMargin)
                XCTAssertLessThanOrEqual(self.width(of: layout, offered: width), width + 0.5, "\(width) points, \(page)")
            }
        }
    }

    func testThePictureShrinksToANarrowWidthAndKeepsItsShape() {
        let size = WelcomeTourPhonePictureView.size
        for width: CGFloat in [200, 272, size.width, 400] {
            let picture = WelcomeTourPhonePictureView(picture: .note)
            #if os(macOS)
            let fitted = NSHostingController(rootView: picture).sizeThatFits(in: CGSize(width: width, height: 2_000))
            #else
            let fitted = UIHostingController(rootView: picture).sizeThatFits(in: CGSize(width: width, height: 2_000))
            #endif
            XCTAssertLessThanOrEqual(fitted.width, width + 0.5, "\(width)")
            let drawnWidth = min(width, size.width)
            XCTAssertEqual(fitted.height, drawnWidth * size.height / size.width, accuracy: 1, "\(width)")
        }
    }

    /// Each drawing fits inside its card, the last row included (the first build cut the bottom bar of the note).
    func testEveryDrawingFitsInsideItsCard() {
        let size = WelcomeTourPhonePictureView.size
        let inset = WelcomeTourPhonePictureView.inset
        for picture in WelcomeTourPhonePicture.allCases {
            let drawing = WelcomeTourPhonePictureView.drawing(of: picture).fixedSize(horizontal: false, vertical: true)
            let offered = CGSize(width: size.width - 2 * inset, height: 2_000)
            #if os(macOS)
            let fitted = NSHostingController(rootView: drawing).sizeThatFits(in: offered)
            #else
            let fitted = UIHostingController(rootView: drawing).sizeThatFits(in: offered)
            #endif
            XCTAssertLessThanOrEqual(fitted.height, size.height - 2 * inset, "\(picture)")
            XCTAssertLessThanOrEqual(fitted.width, offered.width + 0.5, "\(picture)")
        }
    }

    private func height<Content: View>(of view: Content, offered width: CGFloat) -> CGFloat {
        let offered = CGSize(width: width, height: 2_000)
        #if os(macOS)
        return NSHostingController(rootView: view).sizeThatFits(in: offered).height
        #else
        return UIHostingController(rootView: view).sizeThatFits(in: offered).height
        #endif
    }

    /// On a short page (iPhone Duo's outer display) the picture gives up the height the words need, down to its least.
    func testAPicturesHeightIsWhatTheWordsLeaveOfThePage() {
        func column(availableHeight: CGFloat) -> some View {
            WelcomeTourPhonePageColumn(spacing: 20, availableHeight: availableHeight) {
                WelcomeTourPhonePictureView(picture: .note)
                Color.clear.frame(height: 300)
            }
        }
        let least = WelcomeTourPhonePageColumn.minimumPictureHeight
        XCTAssertEqual(height(of: column(availableHeight: 0), offered: 360), 200 + 20 + 300, accuracy: 1, "Not measured yet: the picture's full size.")
        XCTAssertEqual(height(of: column(availableHeight: 900), offered: 360), 200 + 20 + 300, accuracy: 1, "Room for everything.")
        XCTAssertEqual(height(of: column(availableHeight: 460), offered: 360), 460, accuracy: 1, "The page is filled exactly.")
        XCTAssertEqual(height(of: column(availableHeight: 200), offered: 360), least + 20 + 300, accuracy: 1, "The page scrolls.")
    }

    /// The columns share the width evenly on a flat display, and on a folded one the room between them is on the fold:
    /// the middle of iPhone Duo's inner display (951 points wide, 867 of them the page's).
    func testTheTwoColumnsLeaveTheirRoomOnTheFold() throws {
        let margin = WelcomeTourPhonePageLayout.sideMargin, spacing = WelcomeTourPhonePageLayout.columnSpacing
        let pageWidth: CGFloat = 867
        let evenWidths = WelcomeTourPhonePageColumns(leadingFraction: 0.5).columnWidths(inWidth: pageWidth - 2 * margin)
        XCTAssertEqual(evenWidths[0], evenWidths[1], accuracy: 0.01)
        XCTAssertEqual(evenWidths[0] + spacing + evenWidths[1], pageWidth - 2 * margin, accuracy: 0.01)

        let fold = CGRect(x: 455, y: 0, width: 40, height: 669)
        XCTAssertNil(WelcomeTourPhonePageLayout.foldFraction(dividingAt: [], pageWidth: pageWidth))
        let fraction = try XCTUnwrap(WelcomeTourPhonePageLayout.foldFraction(dividingAt: [fold], pageWidth: pageWidth))
        let widths = WelcomeTourPhonePageColumns(leadingFraction: fraction).columnWidths(inWidth: pageWidth - 2 * margin)
        XCTAssertEqual(margin + widths[0] + spacing / 2, fold.midX, accuracy: 0.01)
        XCTAssertEqual(widths[0] + spacing + widths[1], pageWidth - 2 * margin, accuracy: 0.01)
    }
}
