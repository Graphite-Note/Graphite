/**
 * File: MacNoteAddPropertyRowTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Add Property on every Mac note: the row under the title of a note in Live Preview while it has no
 *              Properties panel, which makes room for itself and goes when the note has a frontmatter; Add Property… in the
 *              Insert menu; and the kind a new property is added with.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacNoteAddPropertyRowTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    private func editor(text: String) async throws -> MacMarkdownEditorFixture {
        let editor = try await MacMarkdownEditorFixture(text: text)
        fixture = editor
        editor.textView.inlineTitle = ("Note", NSFont.boldSystemFont(ofSize: 30), .labelColor)
        return editor
    }

    func testANoteWithoutPropertiesShowsAddPropertyUnderItsTitleAndTheTextStartsBelowIt() async throws {
        let editor = try await editor(text: "Hello\n")
        let insetWithoutRow = editor.textView.textContainerInset.height
        editor.textView.updateAddPropertyRow(session: editor.session, addProperty: {})
        try await waitUntil("The row reports its height") { editor.textView.layoutSubtreeIfNeeded(); return editor.textView.addPropertyRowHeight > 0 }
        let title = try XCTUnwrap(editor.textView.inlineTitleLabel)
        let row = try XCTUnwrap(editor.textView.addPropertyRowHost)
        XCTAssertEqual(editor.textView.addPropertyRowHeight, NoteTitleAddProperty.buttonHeight, accuracy: 1)
        XCTAssertGreaterThanOrEqual(row.frame.minY, title.frame.maxY - 0.5, "Under the title")
        XCTAssertEqual(editor.textView.textContainerInset.height, insetWithoutRow + editor.textView.addPropertyRowHeight, accuracy: 0.5,
                       "The text starts as far lower as the row is high")
        XCTAssertLessThanOrEqual(row.frame.maxY, editor.textView.textContainerInset.height, "The row is above the text")
        let padding = try XCTUnwrap(editor.textView.textContainer).lineFragmentPadding
        XCTAssertEqual(row.frame.minX + NoteTitleAddProperty.labelInset, editor.textView.textContainerInset.width + padding, accuracy: 0.5,
                       "The row's label lines up with the text")
    }

    func testTheRowGoesWhenTheNoteHasAFrontmatterAndComesBackWhenItDoesNot() async throws {
        let editor = try await editor(text: "Hello\n")
        let insetWithoutRow = editor.textView.textContainerInset.height
        editor.textView.updateAddPropertyRow(session: editor.session, addProperty: {})
        try await waitUntil("The row shows") { editor.textView.layoutSubtreeIfNeeded(); return editor.textView.addPropertyRowHeight > 0 }
        editor.session.text = "---\ncourse: EE\n---\nHello\n"
        try await waitUntil("The Properties panel offers Add Property itself, so the row goes") { editor.textView.layoutSubtreeIfNeeded(); return editor.textView.addPropertyRowHeight == 0 }
        XCTAssertEqual(editor.textView.textContainerInset.height, insetWithoutRow, accuracy: 0.5)
        editor.session.text = "Hello\n"
        try await waitUntil("The row comes back") { editor.textView.layoutSubtreeIfNeeded(); return editor.textView.addPropertyRowHeight > 0 }
    }

    /// Obsidian's "Right-to-left" setting puts a note's properties at the right, and with them the row that starts them.
    func testTheRowStandsAtTheRightInAVaultFromRightToLeft() async throws {
        let editor = try await editor(text: "Hello\n")
        for runsFromRightToLeft in [false, true] {
            editor.textView.runsFromRightToLeft = runsFromRightToLeft
            editor.textView.updateAddPropertyRow(session: editor.session, addProperty: {})
            try await waitUntil("The row stands at the \(runsFromRightToLeft ? "right" : "left")") {
                editor.textView.layoutSubtreeIfNeeded()
                guard let row = editor.textView.addPropertyRowHost, let picture = row.bitmapImageRepForCachingDisplay(in: row.bounds) else { return false }
                row.cacheDisplay(in: row.bounds, to: picture)
                func isDrawn(_ columns: Range<Int>) -> Bool {
                    columns.contains { column in (0..<picture.pixelsHigh).contains { line in (picture.colorAt(x: column, y: line)?.alphaComponent ?? 0) > 0.3 } }
                }
                let isAtTheLeft = isDrawn(0..<picture.pixelsWide / 2), isAtTheRight = isDrawn(picture.pixelsWide / 2..<picture.pixelsWide)
                return runsFromRightToLeft ? isAtTheRight && !isAtTheLeft : isAtTheLeft && !isAtTheRight
            }
        }
    }

    func testNoActionTakesTheRowAwayAndItsRoomWithIt() async throws {
        let editor = try await editor(text: "Hello\n")
        let insetWithoutRow = editor.textView.textContainerInset.height
        editor.textView.updateAddPropertyRow(session: editor.session, addProperty: {})
        try await waitUntil("The row shows") { editor.textView.layoutSubtreeIfNeeded(); return editor.textView.addPropertyRowHeight > 0 }
        editor.textView.updateAddPropertyRow(session: editor.session, addProperty: nil)
        XCTAssertNil(editor.textView.addPropertyRowHost)
        XCTAssertEqual(editor.textView.textContainerInset.height, insetWithoutRow, accuracy: 0.5)
    }

    /// AppKit's text view leaves its subviews out of what VoiceOver finds.
    func testVoiceOverFindsTheTitleAndAddPropertyInTheNotesText() async throws {
        HostedAccessibility.turnOn(for: self)
        let editor = try await editor(text: "Hello\n")
        var presses = 0
        editor.textView.updateAddPropertyRow(session: editor.session, addProperty: { presses += 1 })
        var addProperty: HostedAccessibilityElement?
        try await waitUntil("VoiceOver finds Add Property") {
            addProperty = HostedAccessibility.elements(in: editor.textView).first { element in element.isButton && element.label.contains("Add Property") }
            return addProperty != nil
        }
        try XCTUnwrap(addProperty).press()
        XCTAssertEqual(presses, 1)
        XCTAssertTrue(HostedAccessibility.elements(in: editor.textView).contains { element in element.value == "Note" }, "The title")
    }

    func testTheInsertMenuOffersAddPropertyWhenThePaneDoes() throws {
        var started = 0
        var paneActions = EditorActions()
        paneActions.addProperty = { started += 1 }
        let entries = EditorContextMenuContent.insertMenuEntries(actions: Self.menuActions(), editorActions: paneActions)
        let entry = try XCTUnwrap(Self.flattened(entries).first { entry in entry.title == "Add Property…" })
        guard case .action(let isEnabled, let perform) = entry.content else { return XCTFail("An action") }
        XCTAssertTrue(isEnabled)
        perform()
        XCTAssertEqual(started, 1)
        let withoutProperties = EditorContextMenuContent.insertMenuEntries(actions: Self.menuActions(), editorActions: EditorActions())
        XCTAssertNil(Self.flattened(withoutProperties).first { entry in entry.title == "Add Property…" }, "Not while Properties is off")
    }

    func testAddPropertyIsACommandOfSettingsKeyboardShortcuts() {
        XCTAssertEqual(GraphiteCommand.addProperty.group, .editor)
        XCTAssertEqual(GraphiteCommand.addProperty.corePlugin, .properties)
        XCTAssertTrue(GraphiteCommand.available(on: .current).contains(.addProperty))
    }

    private static func menuActions() -> EditorContextMenuActions {
        EditorContextMenuActions(run: { _ in }, noteState: { ("" as NSString, NSRange(location: 0, length: 0)) }, apply: { _ in },
                                 insertBlock: { _ in }, colors: nil, insertColor: { _, _ in }, linkToNote: {}, template: nil)
    }

    private static func flattened(_ entries: [EditorContextMenuEntry]) -> [EditorContextMenuEntry] {
        entries.flatMap { entry -> [EditorContextMenuEntry] in
            switch entry.content {
            case .action: [entry]
            case .submenu(let inner), .group(let inner): flattened(inner)
            }
        }
    }
}
#endif
