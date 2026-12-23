#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A web page pasted into the Mac editor becomes Markdown unless "Auto Convert HTML on
/// Paste" is off (HUNT-249). The paste reads a pasteboard of the test's own, never the clipboard.
@MainActor
final class MacEditorPastedHTMLTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        try await super.tearDown()
    }

    private static func textView(in view: NSView) -> MarkdownMacTextView? {
        if let textView = view as? MarkdownMacTextView { return textView }
        for subview in view.subviews {
            if let textView = textView(in: subview) { return textView }
        }
        return nil
    }

    private func showEditor() async throws -> MarkdownMacTextView {
        let vault = try TemporaryVault.make(prefix: "PasteVault", for: self).root
        try Data("".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let store = VaultStore(root: vault)
        let path = try VaultPath("Note.md")
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        let editor = NativeMarkdownEditor(session: session, configuration: EditorConfiguration(), headingScrollRequest: nil, follow: { _, _ in })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        self.window = window
        window.contentView = NSHostingView(rootView: editor)
        window.showInvisibly()
        var foundTextView: MarkdownMacTextView?
        try await waitUntil("SwiftUI makes the editor") {
            window.contentView?.layoutSubtreeIfNeeded()
            foundTextView = window.contentView.flatMap { contentView in Self.textView(in: contentView) }
            return foundTextView != nil
        }
        return try XCTUnwrap(foundTextView)
    }

    private func makePasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("GraphiteMacEditorPastedHTMLTests-" + UUID().uuidString))
        addTeardownBlock { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("<p>See <strong>this</strong> page</p>", forType: .html)
        pasteboard.setString("See this page", forType: .string)
        return pasteboard
    }

    func testPastedHTMLBecomesMarkdown() async throws {
        let textView = try await showEditor()
        textView.pastingPasteboard = makePasteboard()
        textView.convertsPastedHTML = true

        textView.paste(nil)
        try await waitUntil("the converted text is in the note", timeoutSeconds: 10) { !textView.string.isEmpty }

        XCTAssertEqual(textView.string, "See **this** page")
    }

    /// Code copied from a page became Markdown inside the code: a second fence, stars and links (HUNT-935).
    func testInACodeBlockThePlainTextIsPasted() async throws {
        let textView = try await showEditor()
        textView.string = "```\n\n```\n"
        textView.setSelectedRange(NSRange(location: 4, length: 0))
        textView.convertsPastedHTML = true
        XCTAssertFalse(textView.pasteConvertedHTML(from: makePasteboard()))
        textView.setSelectedRange(NSRange(location: 9, length: 0))
        XCTAssertTrue(textView.pasteConvertedHTML(from: makePasteboard()))
    }

    /// A code editor's copy is pasted as its plain text, and one Undo takes it out again (HUNT-935).
    func testACodeEditorsCopyIsPastedAsItsPlainTextAndUndoneAtOnce() async throws {
        let textView = try await showEditor()
        textView.allowsUndo = true
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        pasteboard.setString("<div style=\"white-space: pre;\"><div><span>if a:</span></div><div><span>    b</span></div></div>", forType: .html)
        pasteboard.setString("if a:\n    b", forType: .string)
        textView.pastingPasteboard = pasteboard
        textView.convertsPastedHTML = true

        textView.paste(nil)
        try await waitUntil("the code is in the note", timeoutSeconds: 10) { !textView.string.isEmpty }
        XCTAssertEqual(textView.string, "if a:\n    b")
        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, "")
    }

    func testWithTheOptionOffTheHTMLIsNotConverted() async throws {
        let textView = try await showEditor()
        textView.convertsPastedHTML = false
        XCTAssertFalse(textView.pasteConvertedHTML(from: makePasteboard()))
        XCTAssertEqual(textView.string, "")
    }

    /// The page went where the cursor had been before plugins were asked about the paste, in a note changed since (HUNT-486).
    func testHTMLPastedWhilePluginsAreAskedGoesToTheCursorOfANoteChangedMeanwhile() async throws {
        let textView = try await showEditor()
        textView.string = "A long first line of the note"
        textView.setSelectedRange(NSRange(location: 20, length: 9))
        textView.pastingPasteboard = makePasteboard()
        textView.convertsPastedHTML = true
        var answer: CheckedContinuation<Bool, Never>?
        textView.offerPasteToPlugins = { _, _ in await withCheckedContinuation { continuation in answer = continuation } }

        textView.paste(nil)
        try await waitUntil("the plugins are asked") { answer != nil }
        textView.string = "Short "
        textView.setSelectedRange(NSRange(location: 6, length: 0))
        answer?.resume(returning: false)
        try await waitUntil("the text is pasted", timeoutSeconds: 10) { textView.string != "Short " }

        XCTAssertEqual(textView.string, "Short See this page")
    }

    /// The page was lost without a word when another note opened in the tab before it was read.
    func testHTMLReadAfterTheEditorIsGoneGoesIntoItsNote() async throws {
        let textView = try await showEditor()
        let session = try XCTUnwrap((textView.delegate as? NativeMarkdownEditor.Coordinator)?.session)
        textView.pastingPasteboard = makePasteboard()
        textView.convertsPastedHTML = true
        var answer: CheckedContinuation<Bool, Never>?
        textView.offerPasteToPlugins = { _, _ in await withCheckedContinuation { continuation in answer = continuation } }

        textView.paste(nil)
        try await waitUntil("the plugins are asked") { answer != nil }
        window?.contentView = nil
        try await waitUntil("the editor leaves the screen") { !session.isEditorAttached }
        answer?.resume(returning: false)
        try await waitUntil("the page is in its note", timeoutSeconds: 10) { session.text == "See **this** page" && !session.hasUnsavedChanges }
    }
}
#endif
