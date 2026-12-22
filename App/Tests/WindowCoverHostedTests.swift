/**
 * File: WindowCoverHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: On the iPad, the menu bar's commands of the tabs do nothing while a sheet covers them (HUNT-883).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
@testable import GraphiteUI

@MainActor
final class WindowCoverHostedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testNothingActsOnTheTabsBehindASheet() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let shownWindow = UIWindow(windowScene: scene), root = UIViewController()
        shownWindow.rootViewController = root
        shownWindow.makeKeyAndVisible()
        window = shownWindow
        let cover = WindowCover()
        cover.follow(shownWindow)
        let actions = WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {},
                                    showSidebar: {}, showLinksInspector: {}, create: { _ in }, showTemplatePicker: {}, showTabOverview: {}, cover: cover)
        var actionCount = 0
        actions.actOnTabs { actionCount += 1 }
        XCTAssertEqual(actionCount, 1)

        let sheet = UIViewController()
        sheet.modalPresentationStyle = .pageSheet
        root.present(sheet, animated: false)
        try await waitUntil("the sheet is shown") { root.presentedViewController === sheet && !sheet.isBeingPresented }
        actions.actOnTabs { actionCount += 1 }
        XCTAssertEqual(actionCount, 1, "The sheet covers the tabs.")

        root.dismiss(animated: false)
        try await waitUntil("the sheet has gone") { root.presentedViewController == nil }
        actions.actOnTabs { actionCount += 1 }
        XCTAssertEqual(actionCount, 2)
    }
}
#endif
