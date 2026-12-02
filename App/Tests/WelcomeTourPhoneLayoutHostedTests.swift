/**
 * File: WelcomeTourPhoneLayoutHostedTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: On iOS, the iPhone's welcome tour fits the screen's width at every iPhone width and text size: the tour
 *              with its footer on each page, and each page's words and picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

/// Reported from TestFlight on 2026-12-02: on an iPhone the whole tour was wider than the screen (the footer's dots took
/// 44 points each), its title, lines, Skip, Back and Next cut at both sides. The package's `WelcomeTourPhoneLayoutTests`
/// check the widths on the Mac; these check them with iOS's fonts, from the standard text size to the largest, as the
/// screen asks: offered the screen's width, how wide does each part want to be?
@MainActor
final class WelcomeTourPhoneLayoutHostedTests: XCTestCase {
    /// Display Zoom on a 375-point iPhone, then the widths of the iPhones iOS 27 runs on.
    private let phoneWidths: [CGFloat] = [320, 375, 393, 402, 420, 430, 440]
    private let textSizes: [DynamicTypeSize] = [.large, .xxxLarge, .accessibility3, .accessibility5]
    private var phonePages: [WelcomeTourPage] { WelcomeTourPage.pages(for: .phone) }

    private func width(of view: some View, offered width: CGFloat, textSize: DynamicTypeSize) -> CGFloat {
        let controller = UIHostingController(rootView: view.environment(\.dynamicTypeSize, textSize))
        return controller.sizeThatFits(in: CGSize(width: width, height: 4_000)).width
    }

    func testTheTourWithItsFooterFitsEveryIPhoneWidthAndTextSizeOnEveryPage() {
        for width in phoneWidths {
            for textSize in textSizes {
                for page in phonePages {
                    let tour = WelcomeTour(pages: phonePages, isPhoneLayout: true, firstPage: page)
                    XCTAssertLessThanOrEqual(self.width(of: tour, offered: width, textSize: textSize), width + 0.5,
                                             "\(width) points, \(textSize), \(page)")
                }
            }
        }
    }

    func testEveryPageFitsEveryIPhoneWidthAndTextSize() {
        for width in phoneWidths {
            for textSize in textSizes {
                for page in phonePages {
                    let layout = WelcomeTourPhonePageLayout(content: page.content, picture: page.content.phonePage?.picture,
                                                            closeTourForVault: page == phonePages.last ? {} : nil)
                        .padding(.horizontal, WelcomeTourPhonePageLayout.sideMargin)
                    XCTAssertLessThanOrEqual(self.width(of: layout, offered: width, textSize: textSize), width + 0.5,
                                             "\(width) points, \(textSize), \(page)")
                }
            }
        }
    }
}
#endif
