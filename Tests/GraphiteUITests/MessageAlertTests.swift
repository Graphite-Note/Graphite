/**
 * File: MessageAlertTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: How a message is split into an alert's title and text: at its first sentence's end, never inside a name; and
 *              on the Mac that a message that grew while its alert was up is shown whole before it is gone.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MessageAlertTests: XCTestCase {
    func testTheFirstSentenceIsTheTitle() {
        assertParts(of: "“Lecture.md” could not be saved. Check the disk.",
                    title: "“Lecture.md” could not be saved.", detail: "Check the disk.")
        assertParts(of: "  Nothing was copied.  ", title: "Nothing was copied.", detail: "")
        assertParts(of: "", title: "", detail: "")
    }

    func testANumberedOrTitledNameIsNotCutInTheTitle() {
        assertParts(of: "“1. Introduction.md” could not be put back from the trash. It is still there.",
                    title: "“1. Introduction.md” could not be put back from the trash.", detail: "It is still there.")
        assertParts(of: "“What is a cache? Part 2.md” is not UTF-8 text", title: "“What is a cache? Part 2.md” is not UTF-8 text", detail: "")
        assertParts(of: "Graphite could not read “Dr. Smith.pdf”, so it was not imported.",
                    title: "Graphite could not read “Dr. Smith.pdf”, so it was not imported.", detail: "")
    }

    func testAQuotationMarkLeftOpenDoesNotTakeTheWholeMessage() {
        assertParts(of: "“The “odd name.md” could not be saved. Check the disk.",
                    title: "“The “odd name.md” could not be saved.", detail: "Check the disk.")
    }

    func testAListBelowTheFirstLineIsTheText() {
        assertParts(of: "“status” was not renamed in 2 notes:\n1. Plan\n2. Report",
                    title: "“status” was not renamed in 2 notes:", detail: "1. Plan\n2. Report")
    }

    #if os(macOS)
    /// The first item of a slow move fails and its alert is up; the message of the later items is joined to it. The alert kept its
    /// words, and OK dismissed the later ones unread.
    func testAMessageThatGrewWhileItsAlertWasUpIsShownWholeBeforeItIsDismissed() async throws {
        let model = MessageAlertModel()
        // Far off every screen and see-through, as is its alert from the start: nobody sees a test's window.
        let window = NSWindow(contentRect: CGRect(x: -30_000, y: -30_000, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: MessageAlertHost(model: model))
        window.showInvisibly()
        let hiding = NotificationCenter.default.addObserver(forName: NSWindow.willBeginSheetNotification, object: window, queue: nil) { _ in
            MainActor.assumeIsolated { for other in NSApplication.shared.windows { other.alphaValue = 0 } }
        }
        defer {
            NotificationCenter.default.removeObserver(hiding)
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.close()
        }
        func isShown(_ text: String) -> Bool { views(NSTextField.self, in: window.attachedSheet?.contentView).contains { label in label.stringValue.contains(text) } }
        func pressOK() throws { try XCTUnwrap(views(NSButton.self, in: window.attachedSheet?.contentView).first { button in button.title == "OK" }).performClick(nil) }

        let earlierMessages = model.messages
        model.messages.tell("“A.md” could not be moved. Its folder is locked.")
        try await waitUntil("the first alert is up") { isShown("“A.md”") }
        model.messages.tell("“B.md” could not be moved.")
        model.messages.joinMessages(toldSince: earlierMessages)
        try pressOK()
        try await waitUntil("the added words are shown") { isShown("“B.md”") }
        try pressOK()
        try await waitUntil("the alert is gone") { window.attachedSheet == nil && model.messages.shown == nil }

        model.messages.tell("“C.md” could not be moved.")
        try await waitUntil("a later message has its alert") { isShown("“C.md”") }
        try pressOK()
        try await waitUntil("one press dismisses it") { window.attachedSheet == nil && model.messages.shown == nil }
    }

    private func views<Wanted: NSView>(_ type: Wanted.Type, in view: NSView?) -> [Wanted] {
        guard let view else { return [] }
        return (view as? Wanted).map { wanted in [wanted] } ?? view.subviews.flatMap { subview in views(type, in: subview) }
    }
    #endif

    private func assertParts(of message: String, title: String, detail: String, file: StaticString = #filePath, line: UInt = #line) {
        let parts = MessageAlert.parts(of: message)
        XCTAssertEqual(parts.title, title, file: file, line: line)
        XCTAssertEqual(parts.detail, detail, file: file, line: line)
    }
}

#if os(macOS)
@MainActor
@Observable
private final class MessageAlertModel {
    var messages = WindowMessages()
}

private struct MessageAlertHost: View {
    let model: MessageAlertModel

    var body: some View {
        Color.clear.messageAlert(Binding(get: { model.messages.shown }, set: { message in if message == nil { model.messages.dismissShown() } }))
    }
}
#endif
