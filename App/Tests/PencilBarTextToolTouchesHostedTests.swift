/**
 * File: PencilBarTextToolTouchesHostedTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of the fixed Pencil bar with the text tool chosen: a touch anywhere on the bar's row reaches the
 *              bar's own controls, never the clear view behind the row that receives Apple Pencil's double tap and squeeze,
 *              which took the touches of the text tool's Bold, Italic, Underline, Smaller, Larger and colour ring
 *              (Docs/Full-colour-choice-todo.md section 9).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Reported 2026-12-11 on an iPad simulator: with the text tool chosen on the fixed bar, none of its buttons took a tap,
/// while its menus and the bar's tools did. The bar is shown at the top of a window as wide as an 11-inch iPad, upright
/// and sideways, and the window is asked which view each point of the row lands on, as UIKit asks it for a touch.
@MainActor
final class PencilBarTextToolTouchesHostedTests: XCTestCase {
    private let barTop: CGFloat = 120
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testNoPointOfTheRowLandsOnThePencilGestureReceiverUpright() async throws {
        try await assertNoPointOfTheRowLandsOnThePencilGestureReceiver(width: 834)
    }

    func testNoPointOfTheRowLandsOnThePencilGestureReceiverSideways() async throws {
        try await assertNoPointOfTheRowLandsOnThePencilGestureReceiver(width: 1_194)
    }

    func testThePencilGestureReceiverIsNeverTheViewATouchLandsOn() {
        let receiver = PencilGestureReceiverView(frame: CGRect(x: 0, y: 0, width: 300, height: 44))
        XCTAssertNil(receiver.hitTest(CGPoint(x: 150, y: 22), with: nil))
    }

    private func assertNoPointOfTheRowLandsOnThePencilGestureReceiver(width: CGFloat) async throws {
        let suiteName = "PencilBarTextToolTouches-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
        let toolbox = PencilToolbox(defaults: defaults)
        toolbox.use(.text)
        let shownWindow = try await showBar(toolbox: toolbox, defaults: defaults, width: width)
        let receiver = try XCTUnwrap(pencilGestureReceiver(in: shownWindow), "the bar has its Pencil gesture receiver")
        let rowFrame = receiver.convert(receiver.bounds, to: shownWindow)
        XCTAssertGreaterThan(rowFrame.width, 300, "the receiver lies behind the bar's row")
        var landingsOnTheReceiver: [CGFloat] = []
        for x in stride(from: rowFrame.minX + 2, to: rowFrame.maxX - 2, by: 4) {
            let point = CGPoint(x: x, y: rowFrame.midY)
            if shownWindow.hitTest(point, with: nil) is PencilGestureReceiverView { landingsOnTheReceiver.append(x) }
        }
        XCTAssertEqual(landingsOnTheReceiver, [], "points of the row \(Int(width)) points wide that land on the receiver")
    }

    /// The fixed bar as a PDF shows it, with the text tool chosen, at the top of a window `width` points wide.
    private func showBar(toolbox: PencilToolbox, defaults: UserDefaults, width: CGFloat) async throws -> UIWindow {
        try await waitUntil("the app's scene is connected") { UIApplication.shared.connectedScenes.contains { $0 is UIWindowScene } }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        PencilToolRowForm.lastShown = nil
        let bar = PencilToolbar(toolbox: toolbox, drawsShapes: .constant(false), addImage: {}, offersTextBoxes: true) {
            EmptyView()
        } trailingControls: {
            Color.clear.frame(width: 130, height: 1)
        }
        let content = VStack(spacing: 0) {
            bar
            Spacer()
        }
        .padding(.top, barTop)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .defaultAppStorage(defaults)
        let shownWindow = UIWindow(windowScene: scene)
        shownWindow.frame = CGRect(x: 0, y: 0, width: width, height: 700)
        shownWindow.rootViewController = UIHostingController(rootView: content)
        shownWindow.makeKeyAndVisible()
        window = shownWindow
        try await waitUntil("the bar's row is shown") {
            PencilToolRowForm.lastShown != nil && self.pencilGestureReceiver(in: shownWindow).map { !$0.bounds.isEmpty } == true
        }
        shownWindow.layoutIfNeeded()
        return shownWindow
    }

    private func pencilGestureReceiver(in window: UIWindow) -> PencilGestureReceiverView? {
        func search(_ view: UIView) -> PencilGestureReceiverView? {
            if let receiver = view as? PencilGestureReceiverView { return receiver }
            for subview in view.subviews { if let found = search(subview) { return found } }
            return nil
        }
        return search(window)
    }
}
#endif
