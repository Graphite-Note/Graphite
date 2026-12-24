/**
 * File: NoteTextUnderPhoneBarHostedTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: The note's text view under the iPhone's bottom bar: its text fades out under the bar (the soft bottom
 *              edge effect) on the iPhone, set as the editor makes it, and keeps UIKit's automatic edge elsewhere. The
 *              heights the bars cover reach it as iPhone Duo opens.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
import SwiftUI
@testable import GraphiteUI

@MainActor
final class NoteTextUnderPhoneBarHostedTests: XCTestCase {
    /// The editor sets the style as it makes the text view, before it is shown (`NativeMarkdownEditor.makeTextView`).
    func testTheTextFadesUnderTheBottomBarOnlyOnTheIPhone() {
        XCTAssertEqual(MarkdownTextView.bottomEdgeStyle(on: .phone), .soft)
        XCTAssertEqual(MarkdownTextView.bottomEdgeStyle(on: .pad), .automatic)
    }

    /// iPhone Duo's bars cover 24 points above a note, none for a moment while the device opens, and then 82. The note took
    /// the passing zero for good and began under the sidebar button (2026-12-24). A window of a test does not repeat the
    /// order in which the device opens, so this holds the rule; the fault itself was seen and checked by hand.
    func testTheCoveredHeightIsTheLastOneAfterThePassingZeroOfADeviceBeingOpened() throws {
        guard PencilToolbarStyle.isPhone else { return } // Only a phone's note runs under its bars.
        let told = CoveredHeights()
        let host = UIHostingController(rootView: CoveredHeightsProbe(told: told).runningUnderPhoneBars())
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        for barHeight: CGFloat in [24, 0, 82] {
            host.additionalSafeAreaInsets.top = barHeight
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            XCTAssertEqual(told.top, host.view.safeAreaInsets.top, accuracy: 0.5, "with a bar of \(barHeight) points")
        }
    }
}

@MainActor private final class CoveredHeights { var top: CGFloat = -1 }

private struct CoveredHeightsProbe: UIViewRepresentable {
    let told: CoveredHeights
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { told.top = context.environment.phoneBarsCoveredInsets.top }
}
#endif
