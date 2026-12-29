/**
 * File: NoteFromTemplateOpensAtTopHostedTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: A note made from a template on the iPhone opens at its top, its title and Properties below the top bar,
 *              every time: the note is made 30 times in a row, at each text size from 16 to 30 twice.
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

/// Run on the iPhone simulator, in the window of a small vault of made-up notes with a Recipe template; nothing here
/// plays sound.
@MainActor
final class NoteFromTemplateOpensAtTopHostedTests: SettingsHostedTestCase {
    /// Every size twice: the first time no Properties of that size were measured yet, so the new note is laid out from
    /// their estimate, the second time they were.
    private static let textSizes = Array(16...30)
    private static let openingCount = 2 * textSizes.count

    private func openVault() async throws -> WorkspaceModel {
        let vault = try TemporaryVault.make(prefix: "NoteFromTemplateTop", files: [
            ".obsidian/templates.json": #"{"folder": "Templates"}"#,
            "Templates/Recipe.md": "---\ncourse: \nminutes: \nservings: \ncover: \ntags:\n  - recipe\n---\n# {{title}}\n\n## Ingredients\n\n- [ ] \n\n## Steps\n\n1.\n",
            "Start.md": "# Start\n\nThe note in front before a note is made.\n",
        ], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        return workspace
    }

    /// One opening in ten came scrolled on the iPhone 17 Pro simulator after the first fix (section 13 of
    /// Docs/Persona-review-fixes-todo.md, #401): Properties under the top bar and the title above it, off screen. It was the
    /// first opening at a text size: the editor kept the cursor in sight right after filling the note, while the Properties
    /// were laid out from their seven source lines, so the cursor seemed below the screen. Without the fix 14 of the 15
    /// first openings came scrolled, and none of the 15 later ones.
    func testANoteMadeFromATemplateOpensAtItsTopEveryTime() async throws {
        guard isPhone else { return }
        let workspace = try await openVault()
        await workspace.open(try VaultPath("Start.md"))
        let controller = try host(GraphiteRootView(workspace: workspace))
        _ = try await shownEditor(of: try XCTUnwrap(workspace.markdownSession), in: controller)

        var scrolledOpenings: [String] = []
        for opening in 1...Self.openingCount {
            let noteInFront = workspace.markdownSession?.path
            workspace.appearance.setBaseFontSize(Self.textSizes[(opening - 1) % Self.textSizes.count])
            // What choosing a template in New Note from Template's list does (`TemplatePicker`, `createsNewNote`).
            let template = try VaultPath("Templates/Recipe.md")
            Task { await workspace.createNote(fromTemplate: template) }
            var madeSession: MarkdownSession?
            try await waitUntil("the note made from the template", timeoutSeconds: 10) {
                guard let session = workspace.markdownSession, session.path != noteInFront, session.text.contains("## Ingredients") else { return false }
                madeSession = session
                return true
            }
            let session = try XCTUnwrap(madeSession)
            let editor = try await shownEditor(of: session, in: controller)
            try await waitUntil("the new note's editor takes the keyboard", timeoutSeconds: 10) { editor.isFirstResponder }
            let restingOffset = try await settledOffset(of: editor)
            let topOffset = -editor.adjustedContentInset.top
            if abs(restingOffset - topOffset) > 1 {
                scrolledOpenings.append("opening \(opening) at size \(workspace.appearance.baseFontSize): offset \(restingOffset), top \(topOffset)")
                if scrolledOpenings.count == 1 { attachWhatIsOnScreen(in: controller, named: "a scrolled opening (\(opening))") }
            }
        }
        XCTAssertEqual(scrolledOpenings, [], "Every note made from the template opens at its top.")
    }

    // MARK: Helpers

    private func shownEditor(of session: MarkdownSession, in controller: UIViewController) async throws -> MarkdownTextView {
        var shown: MarkdownTextView?
        try await waitUntil("the note's editor on screen", timeoutSeconds: 10) {
            shown = Self.textViews(in: controller.view).first { editor in editor.window != nil && editor.bounds.width > 0 && editor.text == session.text }
            return shown != nil
        }
        return try XCTUnwrap(shown)
    }

    /// The editor's offset once it has stayed the same for half a second, the keyboard having come up.
    private func settledOffset(of editor: MarkdownTextView) async throws -> CGFloat {
        var lastOffset = editor.contentOffset.y
        var unchangedSince = Date()
        try await waitUntil("the editor's offset settles", timeoutSeconds: 10, pollingIntervalSeconds: 0.05) {
            let offset = editor.contentOffset.y
            if abs(offset - lastOffset) > 0.5 {
                lastOffset = offset
                unchangedSince = Date()
            }
            return Date().timeIntervalSince(unchangedSince) > 0.5
        }
        return lastOffset
    }

    private static func textViews(in view: UIView) -> [MarkdownTextView] {
        ((view as? MarkdownTextView).map { editor in [editor] } ?? []) + view.subviews.flatMap(textViews)
    }
}
#endif
