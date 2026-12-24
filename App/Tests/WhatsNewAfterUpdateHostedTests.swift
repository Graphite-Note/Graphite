/**
 * File: WhatsNewAfterUpdateHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of when an update counts as seen: once What's New is on the screen, and not when something
 *              open over the window kept the page from showing.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

/// On an iPhone the popover of a tour left at a step was open as What's New came: UIKit refused the page, and the update was
/// recorded as seen all the same, so the page never came (2026-12-23).
@MainActor
final class WhatsNewAfterUpdateHostedTests: XCTestCase {
    private static let earlierBuild = "20261201.0900"
    private static let updatedBuild = "20261223.0900"

    /// The launch's settling, as the root view tells the page's modifier.
    @Observable
    fileprivate final class Launch {
        var isSettled = false
    }

    private struct Window: View {
        let launch: Launch
        let opening: WhatsNewOpening

        var body: some View {
            Color.clear.modifier(AfterUpdateWhatsNew(isReadyToShow: launch.isSettled, opening: opening, currentBuild: WhatsNewAfterUpdateHostedTests.updatedBuild))
        }
    }

    private var window: UIWindow?

    override func tearDown() async throws {
        window?.rootViewController?.dismiss(animated: false)
        window?.isHidden = true
        window = nil
    }

    /// The preferences of a device that last showed the page for an earlier build.
    private func makePreferences() throws -> UserDefaults {
        let preferences = try IsolatedDeviceState.make(prefix: "WhatsNewAfterUpdate", for: self).preferences
        preferences.set(Self.earlierBuild, forKey: WhatsNewPreference.lastShownBuildKey)
        preferences.set(true, forKey: WelcomeTourPreference.shownKey)
        return preferences
    }

    private func recordedBuild(in preferences: UserDefaults) -> String? { preferences.string(forKey: WhatsNewPreference.lastShownBuildKey) }

    private func host(_ launch: Launch, preferences: UserDefaults) throws -> UIViewController {
        let windowScene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let controller = UIHostingController(rootView: Window(launch: launch, opening: WhatsNewOpening()).defaultAppStorage(preferences))
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        return controller
    }

    func testAnUpdateCountsAsSeenOnceThePageIsOnTheScreen() async throws {
        let launch = Launch()
        let preferences = try makePreferences()
        let controller = try host(launch, preferences: preferences)
        XCTAssertEqual(recordedBuild(in: preferences), Self.earlierBuild)
        launch.isSettled = true
        try await waitUntil("the page is on the screen") { controller.presentedViewController?.viewIfLoaded?.window != nil }
        try await waitUntil("the update is recorded") { self.recordedBuild(in: preferences) == Self.updatedBuild }
    }

    /// SwiftUI may close the popover and open the page after all, which then counts. What must not happen is an update recorded
    /// with no page on the screen.
    func testAnUpdateIsNotRecordedWithoutItsPageWhileAPopoverIsOpen() async throws {
        let launch = Launch()
        let preferences = try makePreferences()
        let controller = try host(launch, preferences: preferences)
        let popover = try await presentPopover(over: controller)

        launch.isSettled = true
        var hasShownPage = false
        try await expectThroughout(seconds: 3, "the update is recorded only with its page on the screen") {
            if let presented = controller.presentedViewController, presented !== popover, presented.viewIfLoaded?.window != nil { hasShownPage = true }
            return hasShownPage || self.recordedBuild(in: preferences) == Self.earlierBuild
        }
    }

    /// The page as UIKit refuses it: laid out, and never in a window.
    func testAPageThatUIKitRefusesHasNotArrived() async throws {
        let controller = try host(Launch(), preferences: try makePreferences())
        let popover = try await presentPopover(over: controller)
        var arrivals = 0
        let page = UIHostingController(rootView: Color.clear.background { WindowArrivalReader { arrivals += 1 } })
        controller.present(page, animated: false)
        page.view.layoutIfNeeded()
        try await expectThroughout(seconds: 1, "the refused page has not arrived") { arrivals == 0 }
        XCTAssertTrue(controller.presentedViewController === popover, "UIKit left the popover open and refused the page.")
        XCTAssertNil(page.viewIfLoaded?.window)
    }

    private func presentPopover(over controller: UIViewController) async throws -> UIViewController {
        let popover = UIViewController()
        popover.modalPresentationStyle = .popover
        popover.popoverPresentationController?.sourceView = controller.view
        controller.present(popover, animated: false)
        try await waitUntil("the popover is open") { popover.viewIfLoaded?.window != nil }
        return popover
    }
}
#endif
