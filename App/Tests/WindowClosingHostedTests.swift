/**
 * File: WindowClosingHostedTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Close Window on the iPad: offered while another window remains, it closes its own window's scene and the
 *              app keeps running with the other window; the last window is never closed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
import GraphiteCore
@testable import GraphiteUI

/// Swiping away the window in front in the iPad's app switcher quits the whole app (HUNT-442, iPadOS's rule); Close
/// Window destroys one window's scene instead, which UIKit does without quitting.
@MainActor
final class WindowClosingHostedTests: XCTestCase {
    func testCloseWindowIsOfferedOnlyWhileAnotherWindowRemains() {
        let openSessions = OpenSessionIdentifiers(["first"])
        let windowSessions = WindowSessions { openSessions.identifiers }
        XCTAssertFalse(windowSessions.offersClosing, "Closing the only window would leave Graphite with none.")

        openSessions.identifiers = ["first", "second"]
        windowSessions.recount()
        XCTAssertTrue(windowSessions.offersClosing)

        openSessions.identifiers = ["second"]
        windowSessions.recount()
        XCTAssertFalse(windowSessions.offersClosing, "The other window was closed, by the app switcher or by Close Window.")
    }

    func testTheLastWindowIsNeverClosed() throws {
        let appScene = try foregroundScene()
        let windowSessions = WindowSessions { [appScene.session.persistentIdentifier] }

        windowSessions.close(appScene)

        XCTAssertEqual(windowSessions.count, 1)
        XCTAssertTrue(UIApplication.shared.connectedScenes.contains(appScene))
    }

    /// The command's whole path on a real second window: offered once it connects, it closes that window alone, the app
    /// keeps running with its own window, and it is no longer offered.
    func testCloseWindowClosesItsWindowAndTheAppKeepsItsOtherWindow() async throws {
        // The iPhone runs one window (`MultipleWindowsHostedTests`).
        guard UIApplication.shared.supportsMultipleScenes else { return }
        let appScene = try foregroundScene()
        let scenesBefore = Set(UIApplication.shared.connectedScenes.map(ObjectIdentifier.init))
        let windowSessions = WindowSessions()
        let windowCountBefore = windowSessions.count
        let content = GraphiteWindowContent(vaultIdentifier: nil, opensFreshTabs: true)
        var activationError: (any Error)?

        UIApplication.shared.activateSceneSession(for: UISceneSessionActivationRequest(userActivity: content.userActivity)) { error in
            activationError = error
        }
        try await waitUntil("a second window connects") { UIApplication.shared.connectedScenes.count == scenesBefore.count + 1 }
        XCTAssertNil(activationError)
        let newScene = try XCTUnwrap(UIApplication.shared.connectedScenes.first { scene in !scenesBefore.contains(ObjectIdentifier(scene)) } as? UIWindowScene)
        try await waitUntil("the new window shows a Graphite window") { newScene.windows.contains { window in window.rootViewController != nil } }
        // Counted from the notice that it connected, which can come after its first view.
        try await waitUntil("the window that connected is counted") { windowSessions.count == windowCountBefore + 1 }
        XCTAssertTrue(windowSessions.offersClosing)

        windowSessions.close(newScene)

        XCTAssertEqual(windowSessions.count, windowCountBefore, "A window being closed no longer counts, while UIKit still lists it.")
        try await waitUntil("the new window closes") { !UIApplication.shared.connectedScenes.contains(newScene) }
        try await waitUntil("its session is gone") { !UIApplication.shared.openSessions.contains(newScene.session) }
        XCTAssertTrue(UIApplication.shared.connectedScenes.contains(appScene), "The app and its own window go on.")
        XCTAssertEqual(windowSessions.count, windowCountBefore)
        // The app's own window comes to the front again: the tests that follow draw in it.
        UIApplication.shared.activateSceneSession(for: UISceneSessionActivationRequest(session: appScene.session)) { error in activationError = error }
        try await waitUntil("the app's window is in front again") { appScene.activationState == .foregroundActive }
        XCTAssertNil(activationError)
    }

    /// The window sessions a test says are open.
    @MainActor
    private final class OpenSessionIdentifiers {
        var identifiers: Set<String>

        init(_ identifiers: Set<String>) { self.identifiers = identifiers }
    }

    private func foregroundScene() throws -> UIWindowScene {
        try XCTUnwrap(UIApplication.shared.connectedScenes.first { scene in scene.activationState == .foregroundActive } as? UIWindowScene)
    }
}
#endif
