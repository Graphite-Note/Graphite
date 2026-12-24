/**
 * File: MessageAlertHostedTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The messages of a window that wait for one another each get their alert: one that follows right after another
 *              was dismissed shows too, and none is dismissed unread (HUNT-1789).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteUI

@MainActor
final class MessageAlertHostedTests: SettingsHostedTestCase {
    @Observable final class Model { var messages = WindowMessages() }

    private struct AlertHost: View {
        @Bindable var model: Model

        var body: some View {
            Color.clear.messageAlert(Binding(get: { model.messages.shown }, set: { message in if message == nil { model.messages.dismissShown() } }))
        }
    }

    func testTheMessageThatWaitedShowsOnceTheFirstIsDismissed() async throws {
        let model = Model()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: AlertHost(model: model))
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.rootViewController?.presentedViewController?.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
        }
        func shownAlert() -> UIAlertController? { window.rootViewController?.presentedViewController as? UIAlertController }

        for message in ["First.", "Second."] { model.messages.tell(message) }
        for message in ["First.", "Second."] {
            try await waitUntil("“\(message)” shows") {
                guard let alert = shownAlert() else { return false }
                return alert.title == message && alert.view.window != nil && !alert.isBeingPresented && !alert.isBeingDismissed
            }
            XCTAssertEqual(model.messages.shown, message)
            // A finger's tap: from inside the app the button of an alert answers no accessibilityActivate().
            XCTAssertNil(SynthesizedTouches.unavailableReason)
            let alert = try XCTUnwrap(shownAlert())
            let alertWindow = try XCTUnwrap(alert.view.window)
            let button = try await element(in: alert, "the alert's OK button") { element in element.accessibilityLabel == "OK" }
            let frame = alertWindow.convert(button.accessibilityFrame, from: alertWindow.screen.coordinateSpace)
            let middle = CGPoint(x: frame.midX, y: frame.midY)
            await SynthesizedTouches(window: alertWindow).move(paths: [(middle, middle)], steps: 1, stepSeconds: 0.03, holdSeconds: 0.05)
        }
        try await waitUntil("the last alert goes") { shownAlert() == nil }
        XCTAssertNil(model.messages.shown)
    }
}
#endif
