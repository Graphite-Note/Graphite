/**
 * File: CommunityPluginPageDialogHostedTests.swift
 * ------------------------------------------------
 * Layer: Tests
 * Description: A community plugin's `alert()` and `confirm()` appear on the iPad and the iPhone and the page gets the
 *              person's answer, "Cancel" when the alert goes away unanswered (HUNT-520), in a hosted window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import WebKit
@testable import GraphiteUI

/// A page asks through the plugins' own interface delegate, over a sheet, as from a plugin's settings.
@MainActor
final class CommunityPluginPageDialogHostedTests: XCTestCase {
    private var window: UIWindow!
    private var webView: WKWebView!
    private let messageReceiver = CommunityPluginMessageReceiver()
    private let sheet = UIViewController()

    override func setUp() async throws {
        // An alert's buttons are accessibility elements only while an assistive technology asks for them, so these tests
        // passed only after another one had asked.
        try SettingsHostedTestCase.setAccessibilityRuntimeEnabled(true)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        let screen = UIViewController()
        window.rootViewController = screen
        window.makeKeyAndVisible()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        webView.uiDelegate = messageReceiver
        screen.view.addSubview(webView)
        screen.present(sheet, animated: false)
        try await waitUntil("the sheet is open") { self.sheet.viewIfLoaded?.window != nil && !self.sheet.isBeingPresented }
    }

    override func tearDown() async throws {
        window.isHidden = true
        window.rootViewController = nil
        window = nil
        webView = nil
        try SettingsHostedTestCase.setAccessibilityRuntimeEnabled(false)
    }

    func testAPluginsQuestionIsAskedOverTheSheetInUseAndAnswered() async throws {
        for (button, expectedAnswer) in [("OK", true), ("Cancel", false)] {
            let answer = pageAnswer(to: "return window.confirm('Delete the board?');")
            let alert = try await shownAlert()
            XCTAssertEqual(alert.message, "Delete the board?")
            XCTAssertEqual(alert.actions.map(\.title), ["OK", "Cancel"])
            try await press(button, in: alert)
            let isAccepted = try await answer.value
            XCTAssertEqual(isAccepted, expectedAnswer, "\(button) was pressed.")
        }
    }

    func testThePageGoesOnOnceWhatAPluginSaysIsClosed() async throws {
        let answer = pageAnswer(to: "window.alert('Board exported'); return true;")
        let alert = try await shownAlert()
        XCTAssertEqual(alert.message, "Board exported")
        XCTAssertEqual(alert.actions.map(\.title), ["OK"])
        try await press("OK", in: alert)
        let hasGoneOn = try await answer.value
        XCTAssertTrue(hasGoneOn)
    }

    /// The sheet under the alert closes, as when the note's window goes away: the page is not left waiting.
    func testAQuestionThatGoesAwayUnansweredIsCancelled() async throws {
        let answer = pageAnswer(to: "return window.confirm('Delete the board?');")
        _ = try await shownAlert()
        window.rootViewController?.dismiss(animated: false)
        let isAccepted = try await answer.value
        XCTAssertFalse(isAccepted)
    }

    // MARK: The page and the alert

    private func pageAnswer(to script: String) -> Task<Bool, any Error> {
        let webView = webView!
        return Task { @MainActor in
            try await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page) as? Bool ?? false
        }
    }

    private func shownAlert() async throws -> UIAlertController {
        try await waitUntil("the alert shows", timeoutSeconds: 10) {
            guard let alert = self.sheet.presentedViewController as? UIAlertController else { return false }
            return alert.view.window != nil && !alert.isBeingPresented && !alert.isBeingDismissed
        }
        return try XCTUnwrap(sheet.presentedViewController as? UIAlertController)
    }

    /// A finger's tap on the alert's button: from inside the app its buttons answer no `accessibilityActivate()`.
    private func press(_ title: String, in alert: UIAlertController) async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        try await waitUntil("the alert has a button \(title)") { self.accessibilityElement(labelled: title, in: alert.view) != nil }
        let button = try XCTUnwrap(accessibilityElement(labelled: title, in: alert.view))
        let alertWindow = try XCTUnwrap(alert.view.window)
        let frame = alertWindow.convert(button.accessibilityFrame, from: alertWindow.screen.coordinateSpace)
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        XCTAssertTrue(alertWindow.hitTest(middle, with: nil)?.isDescendant(of: alert.view) == true, "The tap lands on the alert.")
        await SynthesizedTouches(window: alertWindow).move(paths: [(middle, middle)], steps: 1, stepSeconds: 0.03, holdSeconds: 0.05)
        try await waitUntil("the alert closes") { self.sheet.presentedViewController == nil }
    }

    private func accessibilityElement(labelled label: String, in view: UIView) -> NSObject? {
        if view.isAccessibilityElement, view.accessibilityLabel == label { return view }
        for child in view.subviews {
            if let element = accessibilityElement(labelled: label, in: child) { return element }
        }
        return nil
    }
}
#endif
