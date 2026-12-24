/**
 * File: VaultNameAtKeyboardHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The bar with the vault's name at the foot of iPhone Duo's sidebar gives its room to the files while the
 *              keyboard is up, and takes it back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(iOS)
import SwiftUI
import XCTest
@testable import GraphiteUI

/// Seen in the iPhone Duo simulator on 2026-12-24: the vault's name rose with the keyboard to the middle of the file list. The
/// room the keyboard takes is given to the view as a safe area of its height, so no keyboard has to show.
@MainActor
final class VaultNameAtKeyboardHostedTests: XCTestCase {
    private final class MeasuredBar {
        var height: CGFloat?
    }

    private struct ListWithBar: View {
        let givesWay: Bool
        let measured: MeasuredBar

        var body: some View {
            Color.clear.safeAreaInset(edge: .bottom, spacing: 0) {
                Color.gray.frame(height: 60)
                    .modifier(StandingAsideForKeyboard(isEnabled: givesWay))
                    .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in measured.height = height }
            }
        }
    }

    private static let keyboardHeight: CGFloat = 260
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testTheBarGivesItsRoomToTheFilesWhileTheKeyboardIsUp() async throws {
        let (controller, measured) = try show(givesWay: true)
        try await waitUntil("the bar shows") { measured.height == 60 }
        controller.additionalSafeAreaInsets.bottom = Self.keyboardHeight
        try await waitUntil("the bar gives way to the keyboard") { measured.height == 0 }
        controller.additionalSafeAreaInsets.bottom = 0
        try await waitUntil("the bar is back once the keyboard is down") { measured.height == 60 }
    }

    /// The sidebar opened while a note is typed in: the keyboard is there first.
    func testTheBarOfASidebarOpenedOverTheKeyboardTakesNoRoom() async throws {
        let (_, measured) = try show(givesWay: true, keyboardHeight: Self.keyboardHeight)
        try await waitUntil("the bar takes no room") { measured.height == 0 }
    }

    /// The iPad's sidebar has the room, and its bar stays above the keyboard.
    func testTheBarStaysWhereItIsNotToGiveWay() async throws {
        let (controller, measured) = try show(givesWay: false, keyboardHeight: Self.keyboardHeight)
        try await waitUntil("the bar shows") { measured.height == 60 }
        controller.view.layoutIfNeeded()
        XCTAssertEqual(measured.height, 60)
    }

    private func show(givesWay: Bool, keyboardHeight: CGFloat = 0) throws -> (UIViewController, MeasuredBar) {
        let measured = MeasuredBar()
        let controller = UIHostingController(rootView: ListWithBar(givesWay: givesWay, measured: measured))
        controller.additionalSafeAreaInsets.bottom = keyboardHeight
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return (controller, measured)
    }
}
#endif
