/**
 * File: EditorKeyboardReturnHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: The iPad's note gets the keyboard back from what took it: a field that goes, a sheet that is dismissed, and
 *              another tab; and not when the person put the keyboard away.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class EditorKeyboardReturnHostedTests: XCTestCase {
    private let note = "# A note\n\n" + String(repeating: "A line of the note to type in.\n\n", count: 20)

    private func openNoteWithKeyboard(otherNotes: [String: String] = [:]) async throws -> HostedNoteEditor {
        let hosted = try await HostedNoteEditor.open(note, otherNotes: otherNotes, for: self)
        hosted.editor.selectedRange = NSRange(location: 14, length: 0)
        hosted.editor.beginEditing()
        XCTAssertTrue(hosted.editor.isFirstResponder)
        return hosted
    }

    private func takeKeyboard(from hosted: HostedNoteEditor) -> UITextField {
        let field = UITextField(frame: CGRect(x: 40, y: 80, width: 200, height: 40))
        hosted.window.addSubview(field)
        field.becomeFirstResponder()
        return field
    }

    func testTheKeyboardComesBackWhenAPaletteHasGone() async throws {
        let hosted = try await openNoteWithKeyboard()
        let field = takeKeyboard(from: hosted)
        XCTAssertFalse(hosted.editor.isFirstResponder)
        try await waitUntil("the note waits for the keyboard") { hosted.coordinator?.keyboardReturn.isWaiting == true }
        field.resignFirstResponder()
        field.removeFromSuperview()
        try await waitUntil("the note has the keyboard again", timeoutSeconds: 5) { hosted.editor.isFirstResponder }
        XCTAssertEqual(hosted.editor.selectedRange, NSRange(location: 14, length: 0), "The cursor is where it was.")
    }

    func testTheKeyboardComesBackWhenASheetIsDismissed() async throws {
        let hosted = try await openNoteWithKeyboard()
        let sheet = UIViewController()
        sheet.view.backgroundColor = .systemBackground
        let presenter = try XCTUnwrap(hosted.window.rootViewController)
        presenter.present(sheet, animated: false)
        hosted.editor.resignFirstResponder()
        try await waitUntil("the note waits for the keyboard") { hosted.coordinator?.keyboardReturn.isWaiting == true }
        try await expectThroughout(seconds: 1.3, "the note waits as long as the sheet is up") { !hosted.editor.isFirstResponder }
        sheet.dismiss(animated: false)
        try await waitUntil("the note has the keyboard again", timeoutSeconds: 5) { hosted.editor.isFirstResponder }
    }

    func testTheKeyboardStaysAwayWhenThePersonPutItAway() async throws {
        let hosted = try await openNoteWithKeyboard()
        hosted.editor.resignFirstResponder()
        try await expectThroughout(seconds: 0.6, "the keyboard stays away") { !hosted.editor.isFirstResponder }
        XCTAssertEqual(hosted.coordinator?.keyboardReturn.isWaiting, false)
    }

    /// The sidebar's filter stays in the window without the keyboard.
    func testAFieldThatStaysKeepsTheKeyboardAway() async throws {
        let hosted = try await openNoteWithKeyboard()
        let field = takeKeyboard(from: hosted)
        defer { field.removeFromSuperview() }
        try await waitUntil("the note waits for the keyboard") { hosted.coordinator?.keyboardReturn.isWaiting == true }
        field.resignFirstResponder()
        try await waitUntil("the note gives up", timeoutSeconds: 5) { hosted.coordinator?.keyboardReturn.isWaiting == false }
        XCTAssertFalse(hosted.editor.isFirstResponder)
    }

    func testANoteTypedInHasTheKeyboardWhenItsTabComesBack() async throws {
        guard SettingsDevice.current == .pad else { return } // On the phone the note comes back to be read.
        let hosted = try await openNoteWithKeyboard(otherNotes: ["Other.md": "# Another note"])
        let firstTab = hosted.workspace.layout.activeTab.id
        await hosted.workspace.open(try VaultPath("Other.md"), placement: .newTab)
        try await waitUntil("the other note shows") { hosted.editor.window == nil || hosted.editor.isHidden || !hosted.editor.isFirstResponder }
        try await expectThroughout(seconds: 0.5, "the note away has no keyboard") { !hosted.editor.isFirstResponder }
        hosted.workspace.chooseTab(firstTab)
        try await waitUntil("the note has the keyboard again", timeoutSeconds: 5) { hosted.editor.isFirstResponder && hosted.editor.window != nil }
    }
}
#endif
