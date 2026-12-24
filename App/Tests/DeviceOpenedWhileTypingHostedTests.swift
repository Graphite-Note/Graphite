/**
 * File: DeviceOpenedWhileTypingHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Typing goes on when the window's width class changes, as when iPhone Duo is opened or closed: a note
 *              keeps its editor, the cursor and the keyboard, and Find keeps the text typed in it. Links and
 *              Outline does not come over a note typed in, and Return in the command list runs a row once.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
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
    /// The move took longer than the app allows it on a Mac with other builds running, and the tests of what comes after it failed.
    private static let longestMoveOnABusyMac: TimeInterval = 30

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
        editor.typingBeforeAMove.longestMove = Self.longestMoveOnABusyMac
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

    /// Links and Outline stands beside a note on the open display. Closed while the note is typed in, the device brought it up
    /// as a sheet over the note, whose keyboard then lay over the sheet (2026-12-24).
    func testLinksAndOutlineDoesNotCoverANoteTypedInAsTheDeviceCloses() async throws {
        guard isPhone else { return } // The iPad's inspector is the system's.
        let controller = try await openNote()
        try await waitUntil("the note's editor shows", timeoutSeconds: 10) { self.noteTextView(in: controller.view) != nil }
        await follow(try await element(in: controller, "Links and Outline in the note's bar") { object in object.accessibilityLabel == "Links and Outline" })
        try await waitUntil("closed: the sheet shows", timeoutSeconds: 10) { controller.presentedViewController != nil }
        controller.traitOverrides.horizontalSizeClass = .regular
        try await waitUntil("opened: the sheet is gone", timeoutSeconds: 10) { controller.presentedViewController == nil }
        let editor = try XCTUnwrap(noteTextView(in: controller.view))
        editor.typingBeforeAMove.longestMove = Self.longestMoveOnABusyMac
        editor.beginEditing()
        try await waitUntil("opened: the note has the keyboard", timeoutSeconds: 5) { editor.isFirstResponder }

        controller.traitOverrides.horizontalSizeClass = .compact
        var hasTypedSince: ContinuousClock.Instant?
        try await waitUntil("closed again: the note has the keyboard and nothing over it for a second", timeoutSeconds: 8) {
            guard editor.isFirstResponder, editor.window != nil, controller.presentedViewController == nil else { hasTypedSince = nil; return false }
            let start = hasTypedSince ?? ContinuousClock.now
            hasTypedSince = start
            return ContinuousClock.now - start > .seconds(1)
        }
    }

    /// Two notes stand side by side on the open display, so files offer it there, and not on the closed one.
    func testFilesOfferTheOtherSideWhileTheDeviceIsOpen() async throws {
        guard isPhone else { return } // The iPad offers it at every width.
        let vault = try TemporaryVault.make(prefix: "DeviceOpened", files: ["Note.md": "# A note\n", "Matrices.md": "# Matrices\n"], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"))
        let controller = try host(GraphiteRootView(workspace: workspace), horizontalSizeClass: .compact)
        try await waitUntil("closed: one side", timeoutSeconds: 5) { !workspace.offersOtherSide && workspace.placementBeside == .newTab }
        controller.traitOverrides.horizontalSizeClass = .regular
        try await waitUntil("opened: the other side is offered", timeoutSeconds: 5) { workspace.offersOtherSide }
        await workspace.open(try VaultPath("Matrices.md"), placement: .otherGroup)
        try await waitUntil("both notes show", timeoutSeconds: 10) {
            self.textViews(in: controller.view).filter { view in view is MarkdownTextView && view.window != nil }.count == 2
        }
        controller.traitOverrides.horizontalSizeClass = .compact
        try await waitUntil("closed again: one side", timeoutSeconds: 5) { !workspace.offersOtherSide }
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
        XCTAssertFalse(typing.goesOn(at: 100 + typing.longestMove), "Long after the typing ended.")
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

    /// A phone's field reports one press of Return as a key and then as a line break, while the panel is still closing.
    func testReturnReportedTwiceRunsTheRowOnce() async throws {
        guard isPhone else { return } // Elsewhere the field has one line and reports no line break.
        var runCount = 0
        let find = PaletteText()
        let controller = try host(PaletteOfOneRow(find: find) { runCount += 1 }, horizontalSizeClass: .compact)
        try await waitUntil("the field has the keyboard", timeoutSeconds: 10) { self.textViews(in: controller.view).first?.isFirstResponder == true }
        let field = try XCTUnwrap(textViews(in: controller.view).first)
        find.query = "links"
        try await waitUntil("the field shows what to find", timeoutSeconds: 5) { field.text == "links" }
        field.insertText("\n")
        try await waitUntil("Return runs the row", timeoutSeconds: 5) { runCount == 1 }
        field.insertText("\n")
        var looks = 0
        try await waitUntil("the repeated press is taken", timeoutSeconds: 5) {
            looks += 1
            return looks > 10
        }
        XCTAssertEqual(runCount, 1, "A command that shows a panel would hide it again.")
        find.query = "links and"
        try await waitUntil("more is to be found", timeoutSeconds: 5) { field.text == "links and" }
        field.insertText("\n")
        try await waitUntil("Return pressed for other words runs the row, so the field does report each press", timeoutSeconds: 5) { runCount == 2 }
    }

    private func textViews(in view: UIView) -> [UITextView] {
        (view as? UITextView).map { textView in [textView] } ?? view.subviews.flatMap(textViews)
    }
}

/// What a palette finds, set by the test.
@MainActor @Observable
private final class PaletteText {
    var query = ""
}

/// A palette that stays open, with the one row it lists for anything typed.
private struct PaletteOfOneRow: View {
    @Bindable var find: PaletteText
    let run: () -> Void

    var body: some View {
        QuickPalette(prompt: "Type a command…", query: $find.query,
                     items: [PaletteItem(id: "links", title: "Links and Outline", systemImage: "sidebar.right", run: run)],
                     emptyMessage: "No commands match.", close: {})
    }
}
#endif
