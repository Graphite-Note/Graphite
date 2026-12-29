/**
 * File: PropertyFieldListHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The list under a property's field in a real note on the iPhone and the iPad: as wide as the panel, scrolled
 *              by a finger through every match without putting the keyboard away or moving the note, and steady as letters
 *              leave fewer matches.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Asked for 2026-12-28: a property's pictures "cannot scroll after that bunch, and they just look so narrow".
@MainActor
final class PropertyFieldListHostedTests: SettingsHostedTestCase {
    private static let noteText = "---\nsource: \"\"\n---\n# Trip\n\n" + (1...60).map { number in "Paragraph \(number) of the trip.\n\n" }.joined()
    private var controller: UIViewController!

    override func tearDown() async throws {
        controller = nil
        try await super.tearDown()
    }

    func testAFingerScrollsTheListThroughEveryMatchAndTheKeyboardAndTheNoteStay() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (editor, field) = try await openFieldOfANote()
        type("[[IMG", in: field)
        let list = try await list(under: field, in: editor)
        attachWhatIsOnScreen(in: controller, named: "The list under the field")
        // The panel is as wide as the note's column, which a 13-inch iPad's page leaves wide margins around.
        let panelWidth = min(editor.bounds.width - 2 * MarkdownTextView.minimumHorizontalInset, editor.readableColumnWidth)
        XCTAssertGreaterThan(list.frame.width, panelWidth * 0.9, "As wide as the panel, not as the value's column.")
        XCTAssertGreaterThan(list.contentSize.height, 40 * 44, "Every one of the forty pictures.")
        XCTAssertEqual((list.bounds.height - 8) / 52, ((list.bounds.height - 8) / 52).rounded(.down) + 0.5, accuracy: 0.02, "Half a row says that more follow.")

        try await expectThroughout(seconds: 0.6, "the note has come to rest") { true }
        let listFrame = list.convert(list.bounds, to: nil), noteOffset = editor.contentOffset.y
        let touches = SynthesizedTouches(window: try XCTUnwrap(window))
        let middle = CGPoint(x: listFrame.midX, y: listFrame.midY)
        // Down at the first row, where UIKit would hand the drag on to the note and the note would put the keyboard away.
        await touches.drag(from: middle, to: CGPoint(x: middle.x, y: try XCTUnwrap(window).bounds.maxY - 5))
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertEqual(editor.contentOffset.y, noteOffset, accuracy: 0.5, "The note does not take the drag.")
        try await waitUntil("the list has sprung back", timeoutSeconds: 5) { !list.isDecelerating && abs(list.contentOffset.y) < 0.5 }
        // Up, then down past the list's own edge toward the keyboard.
        await touches.drag(from: CGPoint(x: middle.x, y: listFrame.maxY - 10), to: CGPoint(x: middle.x, y: listFrame.minY + 10))
        XCTAssertGreaterThan(list.contentOffset.y, 60, "The finger scrolled the list.")
        XCTAssertTrue(field.isFirstResponder)
        for _ in 0..<2 {
            await touches.drag(from: CGPoint(x: middle.x, y: listFrame.minY + 10), to: CGPoint(x: middle.x, y: try XCTUnwrap(window).bounds.maxY - 5))
        }
        try await waitUntil("the list is back at its first row", timeoutSeconds: 5) { list.contentOffset.y <= 1 }
        XCTAssertTrue(field.isFirstResponder, "A drag on the list never puts the keyboard away.")
        XCTAssertEqual(editor.contentOffset.y, noteOffset, accuracy: 0.5, "The note under the list does not move.")

        for _ in 0..<12 where list.contentOffset.y < list.contentSize.height - list.bounds.height - 1 {
            await touches.drag(from: CGPoint(x: middle.x, y: listFrame.maxY - 6), to: CGPoint(x: middle.x, y: listFrame.minY + 6), steps: 8, holdSeconds: 0.05)
        }
        let last = try await element(in: controller, "the last picture") { object in object.accessibilityLabel == "IMG_4839.png" }
        XCTAssertEqual(last.accessibilityValue, "Attachments")
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertTrue(last.accessibilityActivate())
        try await waitUntil("the link is written", timeoutSeconds: 10) { editor.text.contains("source: \"[[IMG_4839.png]]\"") }
    }

    /// A list of two rows does not scroll: its drag still belongs to it, not to the note.
    func testADragOnAShortListKeepsTheKeyboardToo() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (editor, field) = try await openFieldOfANote()
        type("[[IMG_4839", in: field)
        let list = try await list(under: field, in: editor)
        try await expectThroughout(seconds: 0.6, "the note has come to rest") { true }
        let listFrame = list.convert(list.bounds, to: nil), noteOffset = editor.contentOffset.y
        await SynthesizedTouches(window: try XCTUnwrap(window))
            .drag(from: CGPoint(x: listFrame.midX, y: listFrame.midY), to: CGPoint(x: listFrame.midX, y: try XCTUnwrap(window).bounds.maxY - 5))
        XCTAssertTrue(field.isFirstResponder)
        XCTAssertEqual(editor.contentOffset.y, noteOffset, accuracy: 0.5)
    }

    func testTheNoteIsLaidOutOnceAsLettersLeaveFewerMatchesAndTheListIsClearOfTheKeyboard() async throws {
        let (editor, field) = try await openFieldOfANote()
        type("[[IMG", in: field)
        let list = try await list(under: field, in: editor)
        try await expectThroughout(seconds: 0.6, "the note has come to rest") { true }
        let window = try XCTUnwrap(window)
        let listFrame = list.convert(list.bounds, to: nil)
        let keyboardFrame = try XCTUnwrap(window.rootViewController?.view.keyboardLayoutGuide.layoutFrame)
        XCTAssertFalse(keyboardFrame.isEmpty)
        XCTAssertLessThanOrEqual(listFrame.maxY, keyboardFrame.minY + 1, "All of the list is above the keyboard.")
        let fieldFrame = field.convert(field.bounds, to: nil)
        XCTAssertGreaterThanOrEqual(fieldFrame.minY, window.safeAreaInsets.top - 1, "The field stays in sight with it.")
        let textHeight = editor.contentSize.height
        for letters in ["_48", "3", "9"] {
            type(letters, in: field)
            try await expectThroughout(seconds: 0.3, "the note keeps its height after \(letters)") { abs(editor.contentSize.height - textHeight) < 0.5 }
        }
        XCTAssertNotNil(find(in: controller) { object in object.accessibilityLabel == "IMG_4839.png" })
        XCTAssertNil(find(in: controller) { object in object.accessibilityLabel == "IMG_4801.png" })
    }

    /// Seen on an iPhone simulator with iOS 26.5 on 2026-12-29: with the panel's top above the screen, the note scrolled by the
    /// height of the list that opened, the field left the screen and its keyboard went.
    func testTheFieldKeepsItsPlaceAndTheKeyboardAsTheListOpensInAPanelThatBeginsAboveTheScreen() async throws {
        let (editor, field) = try await openFieldOfANote()
        _ = try await element(in: controller, "a value of the vault") { object in object.accessibilityLabel == "Notebook" }
        try await expectThroughout(seconds: 0.6, "the note has come to rest") { true }
        editor.contentOffset.y += field.convert(field.bounds, to: nil).minY - editor.convert(editor.bounds, to: nil).minY - editor.adjustedContentInset.top - 10
        editor.layoutIfNeeded()
        let fieldTop = field.convert(field.bounds, to: nil).minY
        type("[[IMG", in: field)
        let list = try await list(under: field, in: editor)
        try await waitUntil("the list is long", timeoutSeconds: 10) { list.contentSize.height > 40 * 44 }
        try await expectThroughout(seconds: 0.6, "the field stays with the keyboard") { field.isFirstResponder }
        XCTAssertEqual(field.convert(field.bounds, to: nil).minY, fieldTop, accuracy: 60, "In sight, where it was typed in.")
    }

    /// An empty text property lists what the vault gives it, before a letter is typed.
    func testAnEmptyFieldListsTheVaultsValuesAtOnce() async throws {
        let (_, field) = try await openFieldOfANote()
        XCTAssertEqual(field.text, "")
        let value = try await element(in: controller, "a value of the vault") { object in object.accessibilityLabel == "Notebook" }
        XCTAssertEqual(value.accessibilityValue, "2 notes")
    }

    // MARK: Helpers

    private func type(_ text: String, in field: UITextField) { for character in text { field.insertText(String(character)) } }

    /// The note in its pane, with the property's field open.
    private func openFieldOfANote() async throws -> (MarkdownTextView, UITextField) {
        var files = ["Trip.md": Self.noteText, "One.md": "---\nsource: Notebook\n---\n", "Two.md": "---\nsource: Notebook\n---\n"]
        for number in 0..<40 { files["Attachments/IMG_\(4800 + number).png"] = "" }
        let vault = try TemporaryVault.make(prefix: "PropertyFieldList", files: files, for: self).root
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        for number in 0..<40 { try picture.write(to: vault.appendingPathComponent("Attachments/IMG_\(4800 + number).png")) }
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 30) { workspace.hasCompletedIndexScan }
        let path = try VaultPath("Trip.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        controller = try host(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        try await openPropertiesPanel(in: controller, showing: "source")
        var found: (editor: MarkdownTextView, field: UITextField)?
        try await waitUntil("the property's field", timeoutSeconds: 20) {
            guard let editor = self.editor(in: self.controller.view),
                  let field = self.textFields(in: editor).first(where: { field in field.placeholder == "Empty" }) else { return false }
            found = (editor, field)
            return true
        }
        let (editor, field) = try XCTUnwrap(found)
        XCTAssertTrue(field.becomeFirstResponder())
        return (editor, field)
    }

    /// The list's scroll view in the panel, once it has its rows.
    private func list(under field: UITextField, in editor: MarkdownTextView) async throws -> UIScrollView {
        var found: UIScrollView?
        try await waitUntil("the list under the field", timeoutSeconds: 10) {
            found = editor.subviews.flatMap(self.scrollViews).first { scrollView in scrollView.bounds.height > 40 && scrollView.contentSize.height > 40 }
            return found != nil
        }
        if found == nil { attachWhatIsOnScreen(in: controller, named: "the list under the field") }
        return try XCTUnwrap(found)
    }

    private func editor(in view: UIView) -> MarkdownTextView? {
        if let editor = view as? MarkdownTextView, editor.window != nil { return editor }
        return view.subviews.lazy.compactMap { subview in self.editor(in: subview) }.first
    }
}
#endif
