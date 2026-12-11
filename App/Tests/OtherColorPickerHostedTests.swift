/**
 * File: OtherColorPickerHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Any colour through the rainbow swatch (Docs/Full-colour-choice-todo.md) in the hosted app: the system colour
 *              picker opens in a popover pointing at the swatch, hands back the colour picked once when a tap outside closes
 *              it and nothing when none was picked. The canvas's popover was checked with real taps on the simulators.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import UIKit
import GraphiteCore
@testable import GraphiteUI

/// A popover colour picker has no close button, so UIKit never reports it finishing: the tap outside that closes it must
/// hand the colour back, once, as `PDFMarkColorPickerHostedTests` checks for the PDF marks' picker.
@MainActor
final class OtherColorPickerHostedTests: XCTestCase {
    private var windows: [UIWindow] = []

    override func setUp() async throws {
        // A tap outside the popover is what these tests are about: without touches they fail rather than pass unseen.
        guard SynthesizedTouches.unavailableReason == nil else { throw TouchesUnavailable() }
    }

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        try? PencilBarPlacementHostedTests.setAccessibilityRuntimeEnabled(false)
    }

    func testAColourPickedThenThePopoverClosedByATapOutsideIsHandedBackOnce() async throws {
        let (window, anchor) = try showAnchor()
        var chosenHexes: [String] = []
        OtherColorPicker.present(from: anchor, pointingAt: anchor.bounds, title: "Other Color", startingHex: "#e93147") { hex in chosenHexes.append(hex) }
        let shownPicker = try await waitForPicker(in: window)
        XCTAssertEqual(shownPicker.title, "Other Color")
        XCTAssertEqual(Color(uiColor: shownPicker.selectedColor).sRGBHex, "#e93147", "Starts on the colour it was given.")
        XCTAssertTrue(shownPicker.popoverPresentationController?.sourceView === anchor, "Points at the swatch.")
        shownPicker.delegate?.colorPickerViewController?(shownPicker, didSelect: .orange, continuously: true)
        shownPicker.delegate?.colorPickerViewController?(shownPicker, didSelect: .blue, continuously: false)

        try await tapOutsideThePopover(in: window)

        XCTAssertEqual(chosenHexes, [Color(uiColor: .blue).sRGBHex].compactMap { hex in hex }, "The last colour, once.")
    }

    func testThePopoverClosedWithNothingPickedHandsBackNothing() async throws {
        let (window, anchor) = try showAnchor()
        var chosenHexes: [String] = []
        OtherColorPicker.present(from: anchor, pointingAt: anchor.bounds, title: "Other Color", startingHex: nil) { hex in chosenHexes.append(hex) }
        _ = try await waitForPicker(in: window)

        try await tapOutsideThePopover(in: window)

        XCTAssertTrue(chosenHexes.isEmpty)
    }

    /// In a sheet the picker has a close button: its finishing and the dismissal after it hand the colour back once.
    func testTheCloseButtonAndTheDismissalAfterItHandTheColourBackOnce() async throws {
        let (window, anchor) = try showAnchor()
        var chosenHexes: [String] = []
        OtherColorPicker.present(from: anchor, startingHex: nil) { hex in chosenHexes.append(hex) }
        let shownPicker = try await waitForPicker(in: window, isPopover: false)
        shownPicker.delegate?.colorPickerViewController?(shownPicker, didSelect: .green, continuously: false)

        shownPicker.delegate?.colorPickerViewControllerDidFinish?(shownPicker)
        let presentation = try XCTUnwrap(shownPicker.presentationController)
        presentation.delegate?.presentationControllerDidDismiss?(presentation)
        shownPicker.dismiss(animated: false)

        XCTAssertEqual(chosenHexes.count, 1)
    }

    /// The rainbow swatch opens the picker and hands each choice to its owner once. Made the whole view of a hosting
    /// controller, SwiftUI leaves the swatch's anchor out of the window, so the picker opens as a sheet over the key
    /// window; in the app it is a popover pointing at the swatch (checked on the iPad simulator).
    func testTheRainbowSwatchOpensThePickerBesideItAndHandsBackTheColour() async throws {
        var chosenHexes: [String] = []
        let swatchView = OtherColorSwatch(title: "Other Color…", startingHex: "#086ddd", diameter: 36) { hex in chosenHexes.append(hex) }
        let hosting = UIHostingController(rootView: swatchView)
        let window = try showWindow(with: hosting)
        try PencilBarPlacementHostedTests.setAccessibilityRuntimeEnabled(true)
        var swatch: NSObject?
        try await waitUntil("the rainbow swatch is shown") {
            swatch = PencilBarPlacementHostedTests.accessibilityElements(in: window).first { element in element.accessibilityLabel == "Other Color…" }
            return swatch != nil
        }
        XCTAssertTrue(try XCTUnwrap(swatch).accessibilityActivate())
        let shownPicker = try await waitForPicker(in: window, isPopover: false)
        XCTAssertEqual(shownPicker.title, "Other Color", "Titled as the swatch, without its ellipsis.")
        XCTAssertEqual(Color(uiColor: shownPicker.selectedColor).sRGBHex, "#086ddd")
        let teal = UIColor(red: 0x1a / 255.0, green: 0x7f / 255.0, blue: 0x6b / 255.0, alpha: 1)
        shownPicker.delegate?.colorPickerViewController?(shownPicker, didSelect: teal, continuously: false)
        shownPicker.delegate?.colorPickerViewControllerDidFinish?(shownPicker)
        shownPicker.dismiss(animated: false)

        XCTAssertEqual(chosenHexes, ["#1a7f6b"])
    }

    // MARK: Fixture

    private struct TouchesUnavailable: Error {}

    /// A window with a small view near its top, where a row of swatches is.
    private func showAnchor() throws -> (UIWindow, UIView) {
        let controller = UIViewController()
        controller.view.backgroundColor = .white
        let window = try showWindow(with: controller)
        let anchor = UIView(frame: CGRect(x: window.bounds.midX - 18, y: 140, width: 36, height: 36))
        controller.view.addSubview(anchor)
        return (window, anchor)
    }

    private func showWindow(with controller: UIViewController) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        windows.append(window)
        return window
    }

    private func waitForPicker(in window: UIWindow, isPopover: Bool = true) async throws -> UIColorPickerViewController {
        var picker: UIColorPickerViewController?
        try await waitUntil("the colour picker is shown") {
            picker = Self.presentedPicker(in: window)
            return picker != nil && picker?.isBeingPresented == false
        }
        let shownPicker = try XCTUnwrap(picker)
        // The hosted suite runs on an iPad, where a popover stays one; in a compact width it would be a sheet.
        if isPopover { XCTAssertEqual(shownPicker.modalPresentationStyle, .popover, "A popover, which has no close button.") }
        return shownPicker
    }

    private static func presentedPicker(in window: UIWindow) -> UIColorPickerViewController? {
        var presenter = window.rootViewController
        while let presented = presenter?.presentedViewController {
            if let picker = presented as? UIColorPickerViewController { return picker }
            presenter = presented
        }
        return nil
    }

    /// A finger's tap near the window's bottom corner, far from the popover under the anchor, and the popover gone.
    private func tapOutsideThePopover(in window: UIWindow) async throws {
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [CGPoint(x: 40, y: window.bounds.maxY - 60)])
        await touches.hold(seconds: 0.05)
        touches.end()
        try await waitUntil("the popover is closed") { Self.presentedPicker(in: window) == nil }
    }
}
#endif
