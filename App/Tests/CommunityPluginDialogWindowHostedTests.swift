/**
 * File: CommunityPluginDialogWindowHostedTests.swift
 * --------------------------------------------------
 * Layer: Tests
 * Description: On the iPad, a community plugin's dialog opened from one window does not go to the Settings open in
 *              another one, which hold the plugins' page.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import WebKit
import GraphiteCore
@testable import GraphiteUI

/// Two windows on one vault, both in use, as side by side on an iPad.
@MainActor
final class CommunityPluginDialogWindowHostedTests: XCTestCase {
    private var platformWindows: [UIWindow] = []

    override func tearDown() async throws {
        for platformWindow in platformWindows {
            platformWindow.isHidden = true
            platformWindow.rootViewController = nil
        }
        platformWindows = []
    }

    func testADialogBelongsToTheWindowItWasOpenedFromAndNotToTheSettingsOfAnother() async throws {
        let vault = try TemporaryVault.make(prefix: "PluginVault", for: self).root
        let processServices = try IsolatedWorkspaceDevice.make(for: self).makeServices()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }
            .first { scene in scene.activationState == .foregroundActive })
        var windows: [WorkspaceModel] = []
        for _ in 0..<2 {
            let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
            try await window.openFolderAsVault(vault)
            windows.append(window)
            let platformWindow = UIWindow(windowScene: scene), screen = UIViewController(), parkingView = UIView()
            platformWindow.rootViewController = screen
            platformWindow.isHidden = false
            screen.view.addSubview(parkingView)
            window.communityPlugins.park(in: parkingView, of: ObjectIdentifier(window))
            platformWindows.append(platformWindow)
        }
        let host = windows[0].communityPlugins
        XCTAssertIdentical(host, windows[1].communityPlugins)
        // The first window's Settings, a sheet of it, hold the plugins' page.
        let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        platformWindows[0].rootViewController?.view.addSubview(page)

        windows[0].windowCameToFront()
        XCTAssertTrue(host.messageReceiver.isWindowInFront(page), "Opened from these Settings, a dialog stays in them.")
        windows[1].windowCameToFront()
        XCTAssertFalse(host.messageReceiver.isWindowInFront(page), "Opened from the other window, it goes there.")
        XCTAssertIdentical(host.platformWindowActedOn, platformWindows[1])

        // `alert()` comes up in the same window.
        let answer = Task { @MainActor in await host.messageReceiver.showDialog(CommunityPluginPageDialog(message: "Saved", offersCancel: false), page) }
        let screen = try XCTUnwrap(platformWindows[1].rootViewController)
        try await waitUntil("the alert is over the window the plugin acts on") { screen.presentedViewController is UIAlertController }
        XCTAssertNil(platformWindows[0].rootViewController?.presentedViewController)
        try await waitUntil("the alert has come up") { screen.presentedViewController?.isBeingPresented == false }
        screen.dismiss(animated: false)
        _ = await answer.value

        for window in windows { window.windowDidClose() }
        try await waitUntil("the last window unloads the plugins") { host.vaultIdentifier == nil }
    }
}
#endif
