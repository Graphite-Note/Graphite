/**
 * File: InPlaceNameFieldMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: A name edited in place (a bookmark's, a template's, a canvas label's) takes the keyboard with its text
 *              selected; Return keeps the name typed, Escape the old one, and a name that cannot be used is not kept.
 *              Also where a canvas puts the field of a group's name.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class InPlaceNameFieldMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { window in window.close() }
        windows = []
    }

    /// What the field ended with.
    private final class Ended {
        var renamedTo: [String] = []
        var cancelCount = 0
    }

    /// The field in a window, once it has the keyboard; returns the window's field editor.
    private func showField(_ ended: Ended, initialText: String = "Lecture",
                           problem: @escaping (String) -> String? = { _ in nil }) async throws -> (NSWindow, NSTextView) {
        let field = InPlaceNameField(initialText: initialText, problem: problem, rename: { name in ended.renamedTo.append(name) },
                                     cancel: { ended.cancelCount += 1 })
        let hosting = NSHostingView(rootView: AnyView(field.frame(width: 220).padding()))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the field takes the keyboard") { window.firstResponder is NSTextView }
        return (window, try XCTUnwrap(window.firstResponder as? NSTextView))
    }

    private func press(_ characters: String, keyCode: UInt16, in window: NSWindow) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                                   isARepeat: false, keyCode: keyCode))
        window.sendEvent(event)
    }

    func testTheNameIsSelectedAndReturnKeepsTheNameTyped() async throws {
        let ended = Ended()
        let (window, editor) = try await showField(ended)
        try await waitUntil("the name is selected, as a renamed file's is") { editor.selectedRange() == NSRange(location: 0, length: 7) }
        editor.insertText("Lab", replacementRange: editor.selectedRange())
        try press("\r", keyCode: 36, in: window)
        try await waitUntil("Return keeps the name") { ended.renamedTo == ["Lab"] }
        XCTAssertEqual(ended.cancelCount, 0)
    }

    func testEscapeKeepsTheOldName() async throws {
        let ended = Ended()
        let (window, editor) = try await showField(ended)
        editor.insertText("Lab", replacementRange: editor.selectedRange())
        try press("\u{1B}", keyCode: 53, in: window)
        try await waitUntil("Escape ends the field") { ended.cancelCount == 1 }
        XCTAssertEqual(ended.renamedTo, [])
    }

    /// ⌘Z showed the old name again, and Return then kept the name that had been taken back: AppKit tells a field's owner
    /// of typing only (HUNT-649).
    func testReturnAfterUndoKeepsTheNameTheFieldShows() async throws {
        let textFieldHistory = MacTextFieldHistory(windows: { [weak self] in self?.windows ?? [] })
        let ended = Ended()
        let (window, editor) = try await showField(ended)
        try await waitUntil("the name is selected") { editor.selectedRange() == NSRange(location: 0, length: 7) }
        editor.insertText("Lab", replacementRange: editor.selectedRange())
        try XCTUnwrap(editor.undoManager).undo()
        XCTAssertEqual(editor.string, "Lecture")
        try press("\r", keyCode: 36, in: window)
        try await waitUntil("Return ends the field") { ended.cancelCount == 1 || !ended.renamedTo.isEmpty }
        XCTAssertEqual(ended.renamedTo, [], "The field showed the old name.")
        withExtendedLifetime(textFieldHistory) {}
    }

    /// Going to another panel of the sidebar dropped the name typed for a bookmark: the field was gone with its list before
    /// it was told that it had lost the keyboard (HUNT-812).
    func testTheNameTypedIsKeptWhenTheFieldGoesAway() async throws {
        let ended = Ended()
        let (window, editor) = try await showField(ended)
        editor.insertText("Lab", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        let hosting = try XCTUnwrap(window.contentView as? NSHostingView<AnyView>)
        hosting.rootView = AnyView(Text("Another panel"))
        try await waitUntil("the name is kept") { !ended.renamedTo.isEmpty || ended.cancelCount > 0 }
        XCTAssertEqual(ended.renamedTo, ["Lab"])
    }

    func testANameThatCannotBeUsedIsNotKeptByReturn() async throws {
        let ended = Ended()
        let (window, editor) = try await showField(ended, problem: { typed in typed.contains("/") ? "A name cannot contain “/”." : nil })
        editor.insertText("a/b", replacementRange: editor.selectedRange())
        try press("\r", keyCode: 36, in: window)
        try press("\u{1B}", keyCode: 53, in: window)
        try await waitUntil("Escape, pressed after Return, ends the field") { ended.cancelCount == 1 }
        XCTAssertEqual(ended.renamedTo, [], "Return did nothing while the name could not be used.")
    }

    func testAGroupsNameFieldSitsAboveItsTopLeftCorner() {
        let center = CanvasLabelFieldPlace.center(aboveGroupAt: CGRect(x: 100, y: 200, width: 400, height: 300))
        XCTAssertEqual(center.x, 100 + CanvasLabelFieldPlace.width / 2, "The field starts where the name is drawn, at the group's left edge.")
        XCTAssertLessThan(center.y, 200, "Above the group, where its name is drawn.")
    }
}
#endif
