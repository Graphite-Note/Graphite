/**
 * File: StrandedTipPopoverHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: A getting-started popover closes when its control leaves the screen, and stays while the control is there.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import TipKit
import UIKit
@testable import GraphiteUI

/// TipKit left the tour's popover open after the note's view buttons had given way to a PDF's, and it took every touch, so
/// Graphite looked frozen until it was closed (2026-12-24).
@MainActor
final class StrandedTipPopoverHostedTests: XCTestCase {
    private struct ControlTip: Tip {
        var title: Text { Text("Reading") }
    }

    private var windows: [UIWindow] = []

    override func tearDown() async throws {
        for window in windows { window.rootViewController?.dismiss(animated: false); window.isHidden = true; window.rootViewController = nil }
        windows = []
    }

    private func showTip() async throws -> (window: UIWindow, control: UIView) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        let control = UIView(frame: CGRect(x: 200, y: 100, width: 44, height: 44))
        controller.view.addSubview(control)
        controller.present(TipUIPopoverViewController(ControlTip(), sourceItem: control), animated: false)
        try await waitUntil("the tip shows") { controller.presentedViewController?.viewIfLoaded?.window != nil }
        return (window, control)
    }

    func testTheTipOfAControlThatLeftClosesAndTouchesReachTheWindowAgain() async throws {
        let (window, control) = try await showTip()
        control.removeFromSuperview()
        await StrandedTipPopover.closeAfterItsControlLeft()
        try await waitUntil("the tip is gone") { window.rootViewController?.presentedViewController == nil }
    }

    func testATipStaysWhileItsControlIsOnScreen() async throws {
        let (window, _) = try await showTip()
        XCTAssertFalse(StrandedTipPopover.close())
        XCTAssertNotNil(window.rootViewController?.presentedViewController)
    }
}
#endif
