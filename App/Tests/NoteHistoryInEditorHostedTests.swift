/**
 * File: NoteHistoryInEditorHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of what is one step of Undo in the note's text view on the iPad and the iPhone, and of who asks for it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The history is Graphite's (`NoteHistory`), and what is typed is taken together as UIKit's own text views do.
@MainActor
final class NoteHistoryInEditorHostedTests: XCTestCase {
    private struct Shown {
        let editor: MarkdownTextView
        let session: MarkdownSession
        let coordinator: NativeMarkdownEditor.Coordinator
    }

    private static let note = "word\n\nlast\n"
    private var window: UIWindow?

    override func tearDown() async throws { closeWindow() }

    private func closeWindow() {
        window?.endEditing(true)
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    /// The note on screen, the cursor behind its first word.
    private func open(_ text: String = note, cursor: Int = 4) async throws -> Shown {
        closeWindow()
        let vault = try TemporaryVault.make(prefix: "NoteHistoryInEditor", files: ["Note.md": text], for: self)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault.root)
        workspace.store = VaultStore(root: vault.root)
        workspace.index = try VaultIndex(databaseURL: vault.root.appendingPathComponent("index.sqlite"))
        let notePath = try VaultPath("Note.md")
        await workspace.open(notePath, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.groups.first.flatMap { group in workspace.layout.tabID(showing: notePath, inGroup: group.id) })
        await workspace.loadDocumentIfNeeded(for: tab)
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        let controller = UIHostingController(rootView: GraphiteRootView(workspace: workspace))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { connectedScene in connectedScene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        self.window = window
        window.rootViewController = controller
        window.makeKeyAndVisible()
        func editor(in parent: UIView) -> MarkdownTextView? {
            parent.subviews.lazy.compactMap { child in (child as? MarkdownTextView) ?? editor(in: child) }.first
        }
        try await waitUntil("the note's editor") { editor(in: controller.view)?.text == text }
        let textView = try XCTUnwrap(editor(in: controller.view))
        textView.beginEditing()
        XCTAssertTrue(textView.isFirstResponder)
        textView.selectedRange = NSRange(location: cursor, length: 0)
        return Shown(editor: textView, session: session, coordinator: try XCTUnwrap(textView.delegate as? NativeMarkdownEditor.Coordinator))
    }

    private func waitForTheNextTurn(_ shown: Shown) async throws {
        try await waitUntil("the turn has ended") { shown.editor.undoManager?.groupingLevel == 0 }
    }

    private func type(_ word: String, in shown: Shown) async throws {
        for letter in word {
            shown.editor.insertText(String(letter))
            try await waitForTheNextTurn(shown)
        }
    }

    private func select(_ location: Int, _ length: Int = 0, in shown: Shown) {
        shown.editor.selectedRange = NSRange(location: location, length: length)
    }

    /// Takes everything back and makes it again; the texts on the way are `texts`, from the newest to the oldest.
    private func assertUndoGoes(through texts: [String], in shown: Shown, _ message: String, line: UInt = #line) {
        let newest = shown.editor.text
        for text in texts {
            shown.editor.undoManager?.undo()
            XCTAssertEqual(shown.editor.text, text, message, line: line)
            XCTAssertEqual(shown.session.text, text, message, line: line)
        }
        XCTAssertFalse(shown.session.undoAvailability.canUndo, message, line: line)
        for text in texts.dropLast().reversed() + [newest] {
            shown.editor.undoManager?.redo()
            XCTAssertEqual(shown.editor.text, text, message, line: line)
        }
        XCTAssertFalse(shown.session.undoAvailability.canRedo, message, line: line)
    }

    func testWhatIsTypedInARowIsOneStep() async throws {
        var shown = try await open()
        try await type(" one\ntwo\n\nthree", in: shown)
        XCTAssertEqual(shown.session.undoAvailability.undoActionName, "Typing")
        assertUndoGoes(through: [Self.note], in: shown, "Words and new lines")

        shown = try await open()
        try await type("abcd", in: shown)
        for _ in 0..<2 {
            shown.editor.deleteBackward()
            try await waitForTheNextTurn(shown)
        }
        try await type("ef", in: shown)
        assertUndoGoes(through: [Self.note], in: shown, "Letters deleted on the way")

        shown = try await open()
        for _ in 0..<3 {
            shown.editor.deleteBackward()
            try await waitForTheNextTurn(shown)
        }
        try await type("xy", in: shown)
        assertUndoGoes(through: [Self.note], in: shown, "Older letters deleted first")

        shown = try await open()
        select(0, 4, in: shown)
        try await type("xyz", in: shown)
        shown.editor.undoManager?.undo()
        XCTAssertEqual(shown.editor.selectedRange, NSRange(location: 0, length: 4), "What was typed over is selected again.")
        shown.editor.undoManager?.redo()
        XCTAssertEqual(shown.editor.selectedRange, NSRange(location: 3, length: 0))
        assertUndoGoes(through: [Self.note], in: shown, "A word typed over a selected one")
    }

    func testTypingElsewhereACorrectionAndACommandAreStepsOfTheirOwn() async throws {
        var shown = try await open()
        try await type("ab", in: shown)
        select(1, in: shown)
        try await type("cd", in: shown)
        assertUndoGoes(through: ["wordab\n\nlast\n", Self.note], in: shown, "Typed elsewhere")

        // As the keyboard's autocorrection replaces a word.
        shown = try await open()
        try await type(" teh", in: shown)
        let end = try XCTUnwrap(shown.editor.selectedTextRange?.end), start = try XCTUnwrap(shown.editor.position(from: end, offset: -3))
        shown.editor.replace(try XCTUnwrap(shown.editor.textRange(from: start, to: end)), withText: "the")
        try await waitForTheNextTurn(shown)
        try await type(" x", in: shown)
        assertUndoGoes(through: ["word the\n\nlast\n", "word teh\n\nlast\n", Self.note], in: shown, "Corrected")

        shown = try await open()
        try await type(" ab", in: shown)
        shown.coordinator.run(.bold, in: shown.editor)
        try await waitForTheNextTurn(shown)
        try await type("cd", in: shown)
        assertUndoGoes(through: ["word **ab**\n\nlast\n", "word ab\n\nlast\n", Self.note], in: shown, "Bold")

        shown = try await open()
        try await type("ab", in: shown)
        shown.editor.insertPastedText(" pasted")
        try await type("cd", in: shown)
        assertUndoGoes(through: ["wordab pasted\n\nlast\n", "wordab\n\nlast\n", Self.note], in: shown, "Pasted")

        shown = try await open("- word\n\nlast\n", cursor: 6)
        try await type("a", in: shown)
        XCTAssertFalse(shown.coordinator.textView(shown.editor, shouldChangeTextIn: shown.editor.selectedRange, replacementText: "\n"))
        try await waitForTheNextTurn(shown)
        try await type("bc", in: shown)
        assertUndoGoes(through: ["- worda\n- \n\nlast\n", "- worda\n\nlast\n", "- word\n\nlast\n"], in: shown, "A list that goes on")
    }

    /// UIKit's own history put the wrong text back here: the two line breaks below were gone.
    func testAComposedWordIsOneStepAndUndoneWhileComposedToo() async throws {
        var shown = try await open()
        try await type("a", in: shown)
        for marked in ["n", "ni"] {
            shown.editor.setMarkedText(marked, selectedRange: NSRange(location: marked.count, length: 0))
            try await waitForTheNextTurn(shown)
        }
        shown.editor.insertText("你")
        try await waitForTheNextTurn(shown)
        XCTAssertNil(shown.editor.markedTextRange)
        assertUndoGoes(through: ["worda\n\nlast\n", Self.note], in: shown, "A composed word")

        shown = try await open()
        try await type("a", in: shown)
        shown.editor.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
        try await waitForTheNextTurn(shown)
        shown.editor.undoManager?.undo()
        XCTAssertEqual(shown.session.text, "worda\n\nlast\n")
        XCTAssertNil(shown.editor.markedTextRange)
    }

    func testAnAccentTypedAfterItsLetterGoesOnWithTheWord() async throws {
        let shown = try await open()
        for letter in [" ", "e", "\u{301}", "ก", "\u{E34}", "x"] {
            shown.editor.insertText(letter)
            try await waitForTheNextTurn(shown)
        }
        assertUndoGoes(through: [Self.note], in: shown, "Letters written in parts")
    }

    /// The keyboard's way in, the letters sent as its keys send them.
    func testTheKeyboardsLettersAreOneStepAndTheSystemKeepsNoHistoryBesideIt() async throws {
        let shown = try await open()
        let keyboardClass = try XCTUnwrap(NSClassFromString("UIKeyboardImpl") as? NSObject.Type)
        func keyboard() -> NSObject? { keyboardClass.perform(NSSelectorFromString("activeInstance"))?.takeUnretainedValue() as? NSObject }
        try await waitUntil("the keyboard") { keyboard() != nil }
        for letter in " xq zv" {
            let lengthBefore = shown.editor.text.utf16.count
            keyboard()?.perform(NSSelectorFromString("addInputString:"), with: String(letter))
            try await waitUntil("the letter is in the note") { shown.editor.text.utf16.count != lengthBefore }
            try await waitForTheNextTurn(shown)
        }
        let typed = shown.session.text
        // UIKit opens and closes groups in its own history around the letters; they are empty and it keeps one at most.
        let systemHistory = try XCTUnwrap(shown.editor.systemUndoManager)
        XCTAssertLessThanOrEqual(systemHistory.undoCount, 1)
        XCTAssertFalse(systemHistory.isUndoRegistrationEnabled)
        while systemHistory.canUndo { systemHistory.undo() }
        XCTAssertEqual(shown.editor.text, typed, "UIKit records no letter beside the note's history.")
        var undoCount = 0
        while shown.editor.undoManager?.canUndo == true, undoCount < 10 {
            shown.editor.undoManager?.undo()
            undoCount += 1
        }
        XCTAssertEqual(shown.session.text, Self.note)
        XCTAssertLessThanOrEqual(undoCount, 3, "The keyboard may correct a word on the way.")
        while shown.editor.undoManager?.canRedo == true { shown.editor.undoManager?.redo() }
        XCTAssertEqual(shown.session.text, typed)
        // The keyboard goes on from the text an Undo left.
        shown.editor.undoManager?.undo()
        let textLeft = shown.session.text, cursor = shown.editor.selectedRange
        keyboard()?.perform(NSSelectorFromString("addInputString:"), with: "k")
        try await waitUntil("the next letter") { shown.session.text == (textLeft as NSString).replacingCharacters(in: cursor, with: "k") }
    }

    /// ⌘Z and the Edit menu ask what has the keyboard; the three-finger gestures ask its undo manager.
    func testTheSystemAsksTheNotesHistoryAndAFieldInsideTheNoteItsOwn() async throws {
        let shown = try await open()
        let undo = NSSelectorFromString("undo:"), redo = NSSelectorFromString("redo:")
        XCTAssertFalse(shown.editor.canPerformAction(undo, withSender: nil))
        try await type("ab", in: shown)
        XCTAssertTrue(shown.editor.target(forAction: undo, withSender: nil) as? UIView === shown.editor)
        XCTAssertTrue(UIApplication.shared.sendAction(undo, to: nil, from: nil, for: nil))
        XCTAssertEqual(shown.session.text, Self.note)
        XCTAssertTrue(UIApplication.shared.sendAction(redo, to: nil, from: nil, for: nil))
        XCTAssertEqual(shown.session.text, "wordab\n\nlast\n")
        XCTAssertEqual(shown.editor.editingInteractionConfiguration, .default, "The system's undo gestures are on.")

        let field = UITextField(frame: CGRect(x: 0, y: 200, width: 200, height: 40))
        shown.editor.addSubview(field)
        XCTAssertTrue(field.becomeFirstResponder())
        field.insertText("q")
        XCTAssertFalse(shown.editor.canPerformAction(undo, withSender: nil), "The field has the keyboard.")
        XCTAssertFalse(field.undoManager is NoteUndoManager)
        field.undoManager?.undo()
        XCTAssertEqual(field.text, "")
        XCTAssertEqual(shown.session.text, "wordab\n\nlast\n")
        field.removeFromSuperview()
    }

    /// The history is let go of with the note, with every text in its steps.
    func testTheHistoryGoesWithTheNote() async throws {
        weak var history: NoteHistory?
        do {
            let vault = try TemporaryVault.make(prefix: "NoteHistoryInEditor", files: ["Note.md": Self.note], for: self)
            let store = VaultStore(root: vault.root), path = try VaultPath("Note.md")
            let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
            session.text = "changed"
            history = session.history
            XCTAssertEqual(history?.undoStepCount, 1)
        }
        try await waitUntil("the history is gone") { history == nil }
    }
}
#endif
