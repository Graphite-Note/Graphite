/**
 * File: NoteUndoOnBothSidesHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of Undo and Redo in a note open on both sides of a split on the iPad.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The iPad's text views keep a history each: what one side changed, and undid, is an edit on the other. On the Mac the
/// sides have one history (`MacSharedNoteHistoryTests`).
@MainActor
final class NoteUndoOnBothSidesHostedTests: XCTestCase {
    /// A table's delimiter row and the properties' lines, which the system's smart dashes once turned into em dashes.
    private static let original = "---\ntopic: heat\n---\n\nFirst.\n\n| a | b |\n| --- | --- |\n| 1 | 2 |\n\nSecond.\n"

    private var window: UIWindow?

    override func tearDown() async throws {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// The editors of the note on both sides, from left to right.
    private func openOnBothSides() async throws -> (left: MarkdownTextView, right: MarkdownTextView, sessions: [MarkdownSession]) {
        let vault = try TemporaryVault.make(prefix: "NoteUndoOnBothSides", files: ["Note.md": Self.original], for: self)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault.root)
        workspace.store = VaultStore(root: vault.root)
        workspace.index = try VaultIndex(databaseURL: vault.root.appendingPathComponent("index.sqlite"))
        let notePath = try VaultPath("Note.md")
        await workspace.open(notePath, placement: .currentTab)
        workspace.splitRight()
        let tabs = workspace.layout.groups.compactMap { group in workspace.layout.tabID(showing: notePath, inGroup: group.id) }
        XCTAssertEqual(tabs.count, 2, "Split Right shows the note on the new side.")
        for tab in tabs { await workspace.loadDocumentIfNeeded(for: tab) }
        let sessions = try tabs.map { tab in try XCTUnwrap(workspace.document(for: tab).markdownSession) }
        for session in sessions { session.viewMode = .source }

        let controller = UIHostingController(rootView: GraphiteRootView(workspace: workspace))
        controller.traitOverrides.horizontalSizeClass = .regular
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { connectedScene in connectedScene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        self.window = window
        window.frame = CGRect(origin: .zero, size: CGSize(width: 1194, height: 834))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        func editor(of session: MarkdownSession) -> MarkdownTextView? {
            Self.editors(in: controller.view).first { editor in (editor.delegate as? NativeMarkdownEditor.Coordinator)?.session === session && editor.window != nil }
        }
        try await waitUntil("the note's editors on both sides") { sessions.allSatisfy { session in editor(of: session)?.text == Self.original } }
        return (try XCTUnwrap(editor(of: sessions[0])), try XCTUnwrap(editor(of: sessions[1])), sessions)
    }

    private static func editors(in parent: UIView) -> [MarkdownTextView] {
        parent.subviews.flatMap { child in ((child as? MarkdownTextView).map { [$0] } ?? []) + editors(in: child) }
    }

    /// Types with the keyboard in `editor`, each letter in an event of its own.
    private func type(_ word: String, after precedingText: String, in editor: MarkdownTextView) async throws {
        // As the app asks: the text view takes the keyboard only after a touch or this.
        editor.beginEditing()
        XCTAssertTrue(editor.isFirstResponder)
        editor.selectedRange = NSRange(location: NSMaxRange((editor.text as NSString).range(of: precedingText)), length: 0)
        for character in word {
            let expectedText = (editor.text as NSString).replacingCharacters(in: editor.selectedRange, with: String(character))
            editor.insertText(String(character))
            try await waitUntil("the letter is in the note") { editor.text == expectedText }
        }
    }

    private func assertBothSidesShow(_ text: String, _ sides: (left: MarkdownTextView, right: MarkdownTextView, sessions: [MarkdownSession]), _ step: String) async throws {
        for session in sides.sessions { XCTAssertEqual(session.text, text, step) }
        try await waitUntil("both sides show it, \(step)") { sides.left.text == text && sides.right.text == text }
    }

    /// Whatever the histories hold, both sides show the same text after each step, and it is one the note had.
    func testUndoAndRedoOfEitherSideLeaveBothSidesAlikeAndNothingGarbled() async throws {
        let sides = try await openOnBothSides()
        let withFirst = Self.original.replacingOccurrences(of: "First.", with: "First one.")
        let withBoth = withFirst.replacingOccurrences(of: "Second.", with: "Second two.")
        try await type(" one", after: "First", in: sides.left)
        try await assertBothSidesShow(withFirst, sides, "typed on the left")
        try await type(" two", after: "Second", in: sides.right)
        try await assertBothSidesShow(withBoth, sides, "typed on the right")

        for (editor, isUndo) in [(sides.left, true), (sides.right, true), (sides.right, false), (sides.left, true), (sides.left, false)] {
            // Also with the keyboard on the other side, as the Undo button of a side is used.
            if isUndo { editor.undoManager?.undo() } else { editor.undoManager?.redo() }
            let text = sides.sessions[0].text
            try await assertBothSidesShow(text, sides, isUndo ? "after an Undo" : "after a Redo")
            XCTAssertEqual(text.filter { character in character == "-" }.count, Self.original.filter { character in character == "-" }.count)
            XCTAssertTrue(text.hasPrefix("---\ntopic: heat\n---\n\nFirst"), text)
            XCTAssertTrue(text.contains("| --- | --- |\n| 1 | 2 |\n\nSecond"), text)
        }
    }

    /// One history, as on the Mac: a word goes at a time, the newest first, whichever side is asked. Not so yet: a word typed
    /// on one side comes letter by letter to the other, whose Undo is an edit on the first.
    func testUndoGoesThroughTheWordsOfBothSidesFromEitherSide() async throws {
        let sides = try await openOnBothSides()
        let withFirst = Self.original.replacingOccurrences(of: "First.", with: "First one.")
        try await type(" one", after: "First", in: sides.left)
        try await assertBothSidesShow(withFirst, sides, "typed on the left")
        try await type(" two", after: "Second", in: sides.right)
        var textsAfterUndo: [String] = []
        for editor in [sides.left, sides.right] {
            editor.undoManager?.undo()
            textsAfterUndo.append(sides.sessions[0].text)
        }
        try await assertBothSidesShow(sides.sessions[0].text, sides, "after both Undos")
        XCTExpectFailure("The sides of a note have a history each on the iPad.", strict: false) {
            XCTAssertEqual(textsAfterUndo, [withFirst, Self.original])
        }
    }
}
#endif
