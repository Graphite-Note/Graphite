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

    func testAnUpdateWhosePageCouldNotOpenIsNotRecorded() async throws {
        let launch = Launch()
        let preferences = try makePreferences()
        let controller = try host(launch, preferences: preferences)
        let popover = UIViewController()
        popover.modalPresentationStyle = .popover
        popover.popoverPresentationController?.sourceView = controller.view
        controller.present(popover, animated: false)
        try await waitUntil("the popover is open") { popover.viewIfLoaded?.window != nil }

        launch.isSettled = true
        // SwiftUI may close the popover after a moment, for any sheet it could not present (iOS 27.2); the page still has to
        // come before the update counts.
        try await expectThroughout(seconds: 2, "the update is not recorded while no page is on the screen") {
            let page = controller.presentedViewController === popover ? nil : controller.presentedViewController
            return self.recordedBuild(in: preferences) == Self.earlierBuild || page?.viewIfLoaded?.window != nil
        }
    }
}
#endif
