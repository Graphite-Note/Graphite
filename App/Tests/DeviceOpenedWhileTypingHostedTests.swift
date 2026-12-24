/**
 * File: DeviceOpenedWhileTypingHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Typing goes on when the window's width class changes, as when iPhone Duo is opened or closed: a note
 *              keeps its editor, the cursor and the keyboard, and Find keeps the text typed in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Opening the Duo while typing closed the keyboard, lost the cursor and emptied Find (#542). The window here is one the
/// test made, whose width class it changes; no display folds. Nothing plays sound.
@MainActor
final class DeviceOpenedWhileTypingHostedTests: SettingsHostedTestCase {
    private func openNote() async throws -> UIHostingController<AnyView> {
        let text = "# A note\n\n" + String(repeating: "A line of the note to type in.\n\n", count: 20)
        let vault = try TemporaryVault.make(prefix: "DeviceOpened", files: ["Note.md": text, "Matrices.md": "# Matrices\n"], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"))
        return try host(GraphiteRootView(workspace: workspace), horizontalSizeClass: .compact)
    }

    private func noteTextView(in root: UIView) -> MarkdownTextView? {
        if let textView = root as? MarkdownTextView, textView.window != nil, !textView.isHidden { return textView }
        return root.subviews.lazy.compactMap { child in self.noteTextView(in: child) }.first
    }

    func testANoteKeepsItsEditorTheCursorAndTheKeyboard() async throws {
        let controller = try await openNote()
        try await waitUntil("the note's editor shows", timeoutSeconds: 10) { self.noteTextView(in: controller.view) != nil }
        let editor = try XCTUnwrap(noteTextView(in: controller.view))
        editor.selectedRange = NSRange(location: 14, length: 0)
        editor.beginEditing()
        XCTAssertTrue(editor.isFirstResponder)

        for widthClass in [UIUserInterfaceSizeClass.regular, .compact] {
            controller.traitOverrides.horizontalSizeClass = widthClass
            let name = widthClass == .regular ? "opened" : "closed again"
            // UIKit ends the typing for a moment, some time after the change, while it moves the note to its other column, and
            // the note takes the keyboard back (`TypingBeforeAMove`).
            var hasTypedSince: ContinuousClock.Instant?
            try await waitUntil("\(name): the note has the keyboard, and keeps it for a second", timeoutSeconds: 8) {
                guard editor.isFirstResponder, editor.window != nil else { hasTypedSince = nil; return false }
                let start = hasTypedSince ?? ContinuousClock.now
                hasTypedSince = start
                return ContinuousClock.now - start > .seconds(1)
            }
            XCTAssertTrue(noteTextView(in: controller.view) === editor, "\(name): the same editor shows the note")
            let touched = window?.hitTest(editor.convert(CGPoint(x: editor.bounds.minX + 60, y: editor.bounds.minY + 200), to: nil), with: nil)
            XCTAssertTrue(touched?.isDescendant(of: editor) == true, "\(name): the files lie over the note: \(String(describing: touched))")
            XCTAssertEqual(editor.selectedRange, NSRange(location: 14, length: 0), "\(name): the cursor is where it was")
        }
    }

    /// Turning the Duo posts notices of a keyboard nobody asked for; only what takes text makes one believed.
    func testOnlyWhatTakesTextMakesAKeyboardNoticeBelieved() {
        let editable = UITextView(), readOnly = UITextView()
        readOnly.isEditable = false
        XCTAssertTrue(KeyboardNotice.takesText(editable))
        XCTAssertFalse(KeyboardNotice.takesText(readOnly))
        XCTAssertTrue(KeyboardNotice.takesText(UITextField()))
        XCTAssertFalse(KeyboardNotice.takesText(UIView()))
        XCTAssertFalse(KeyboardNotice.takesText(nil))
    }

    func testTypingGoesOnOnlyAfterAMoveToTheOtherDisplay() {
        var typing = TypingBeforeAMove()
        typing.widthIs(.regular, at: 90)
        XCTAssertFalse(typing.goesOn(at: 90), "Nothing was typed.")
        typing.typingEnded(at: 100)
        XCTAssertFalse(typing.goesOn(at: 100.4), "A tab chosen again keeps its width.")
        typing.widthIs(.unspecified, at: 100.1)
        typing.widthIs(.regular, at: 100.2)
        XCTAssertFalse(typing.goesOn(at: 100.4), "Out of the window and back is no change of width.")
        typing.widthIs(.compact, at: 100.3)
        XCTAssertTrue(typing.goesOn(at: 100.4), "The device was closed, and the typing ended before the change.")
        XCTAssertFalse(typing.goesOn(at: 100 + TypingBeforeAMove.longestMove), "Long after the typing ended.")
        typing.widthIs(.regular, at: 200)
        typing.typingEnded(at: 200.1)
        XCTAssertTrue(typing.goesOn(at: 200.3), "The device was opened, and the typing ended after the change.")
        typing.typingEnded(at: 210)
        XCTAssertFalse(typing.goesOn(at: 210.1), "Opened long before the typing ended.")
    }

    func testFindKeepsTheTextTypedInIt() async throws {
        guard isPhone else { return } // The iPad's Find is another one at each width.
        let controller = try await openNote()
        await follow(try await element(in: controller, "Find Note in the note's bar") { object in object.accessibilityLabel == "Find Note" })
        // A phone's Find is a text view, for its Return key (`PaletteQueryField`).
        func field() -> UITextView? { textViews(in: controller.view).first { view in !(view is MarkdownTextView) } }
        try await waitUntil("Find has the keyboard", timeoutSeconds: 10) { field()?.isFirstResponder == true }
        field()?.insertText("matr")
        for widthClass in [UIUserInterfaceSizeClass.regular, .compact] {
            controller.traitOverrides.horizontalSizeClass = widthClass
            let name = widthClass == .regular ? "opened" : "closed again"
            try await waitUntil("\(name): Find holds what was typed", timeoutSeconds: 5) { field()?.text == "matr" }
            try await waitUntil("\(name): Find has the keyboard", timeoutSeconds: 5) { field()?.isFirstResponder == true }
        }
    }

    private func textViews(in view: UIView) -> [UITextView] {
        (view as? UITextView).map { textView in [textView] } ?? view.subviews.flatMap(textViews)
    }
}
#endif
