/**
 * File: LinkContextMenuHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: On the iPad a long press on a link to a note gives a context menu with the note's preview above it, and the text
 *              elsewhere gives none.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
@testable import GraphiteCore
@testable import GraphiteUI

/// Docs/iPad-interaction-todo.md, section 6 (the link part): the system asks the text view's context menu interaction for a menu
/// where the press began; it answers for a link a tap would follow and for nothing else.
@MainActor
final class LinkContextMenuHostedTests: XCTestCase {
    private static let note = "# Links\n\nPlain words here, then a [[Target|link to the target]] and more words.\n"

    private func interaction(of editor: UITextView) throws -> UIContextMenuInteraction {
        try XCTUnwrap(editor.interactions.compactMap { interaction in interaction as? UIContextMenuInteraction }
            .first { interaction in interaction.delegate is LinkContextMenu })
    }

    private func configuration(at point: CGPoint, of editor: UITextView) throws -> UIContextMenuConfiguration? {
        let interaction = try interaction(of: editor)
        return (interaction.delegate as? LinkContextMenu)?.contextMenuInteraction(interaction, configurationForMenuAtLocation: point)
    }

    func testALongPressOnALinkAsksForAMenuAndOnPlainTextForNone() async throws {
        XCTAssertEqual(SettingsDevice.current, .pad, "The link menu with a preview is the iPad's; the phone has its own.")
        let note = try await HostedNoteEditor.open(Self.note, otherNotes: ["Target.md": "# Target\n\nThe target note.\n"], for: self)
        let source = note.editor.text as NSString
        let linkRect = try note.rect(of: source.range(of: "link to"))
        let plainRect = try note.rect(of: source.range(of: "Plain"))
        XCTAssertNotNil(try configuration(at: CGPoint(x: linkRect.midX, y: linkRect.midY), of: note.editor), "A link a tap would follow.")
        XCTAssertNil(try configuration(at: CGPoint(x: plainRect.midX, y: plainRect.midY), of: note.editor), "Plain text keeps its own touches.")
    }

    func testTheMenuIsNotOfferedOnALinkBeingEdited() async throws {
        XCTAssertEqual(SettingsDevice.current, .pad, "The link menu with a preview is the iPad's; the phone has its own.")
        let note = try await HostedNoteEditor.open(Self.note, otherNotes: ["Target.md": "# Target\n\nThe target note.\n"], for: self)
        let source = note.editor.text as NSString
        let linkRange = source.range(of: "link to")
        note.editor.beginEditing()
        try await waitUntil("the editor has the keyboard") { note.editor.isFirstResponder }
        note.editor.selectedRange = NSRange(location: linkRange.location + 2, length: 0)
        note.editor.delegate?.textViewDidChangeSelection?(note.editor)
        // The markup at the cursor is revealed on the next turn of the run loop; a tap there edits the link, so a press does too.
        let rect = try note.rect(of: linkRange)
        try await waitUntil("the link's markup shows") { try self.configuration(at: CGPoint(x: rect.midX, y: rect.midY), of: note.editor) == nil }
    }

    func testThePreviewReadsTheLinkedNoteWithItsTitle() async throws {
        let note = try await HostedNoteEditor.open(Self.note, otherNotes: ["Target.md": "# Target\n\nThe target note.\n"], for: self)
        let reading = try XCTUnwrap(note.workspace.linkPreviewReading(at: .large))
        let request = LinkPreviewRequest(target: "Target", isWiki: true, sourceNote: try VaultPath("Note.md"), anchor: .zero, trigger: .press, source: .editor)
        let result = await LinkMenuPreviewResult.read(request, from: reading)
        guard case .shown(let content) = result else { return XCTFail("The preview shows the note: \(result)") }
        XCTAssertEqual(content.title, "Target")
        let controller = LinkMenuPreview.controller(for: request, reading: reading)
        XCTAssertEqual(controller.preferredContentSize, LinkMenuPreview.preferredSize)
    }

    func testALinkToANoteThatIsNotThereHasNothingToPreview() async throws {
        let note = try await HostedNoteEditor.open(Self.note, for: self)
        let reading = try XCTUnwrap(note.workspace.linkPreviewReading(at: .large))
        let request = LinkPreviewRequest(target: "Missing note", isWiki: true, sourceNote: try VaultPath("Note.md"), anchor: .zero, trigger: .press, source: .editor)
        let result = await LinkMenuPreviewResult.read(request, from: reading)
        guard case .nothingToShow = result else { return XCTFail("\(result)") }
    }
}
#endif
