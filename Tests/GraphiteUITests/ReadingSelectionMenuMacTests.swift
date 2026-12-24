/**
 * File: ReadingSelectionMenuMacTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The right-click menu of text selected in the Mac's reading view, in a window of the app.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
import SwiftUI
@testable import GraphiteUI
@testable import Textual
import XCTest

@MainActor
final class ReadingSelectionMenuMacTests: XCTestCase {
    /// Requested in issue 548: a word double-clicked in the reading view is highlighted and made bold from its right-click
    /// menu, and the file says so.
    func testASelectedWordIsHighlightedAndFormattedFromTheRightClickMenu() async throws {
        let note = "A lazy dog sleeps.\n\n> [!note] About dogs\n> A lazy dog is a **happy** dog.\n\n- A quick fox\n- A small cat\n"
        let vault = try TemporaryVault.make(prefix: "ReadingMenuMac", files: ["Dogs.md": note], for: self).root
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Dogs.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .reading
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)

        try await choose(["Highlight Color", HighlightColor.green.title], forWord: "lazy", ofTextWith: "dog is a happy dog", in: window)
        var written = note.replacingOccurrences(of: "> A lazy", with: "> A ==🟢lazy==")
        XCTAssertEqual(session.text, written, "The callout's word, not the first paragraph's")
        try await choose(["Format", "Bold"], forWord: "cat", ofTextWith: "A quick fox", in: window)
        written = written.replacingOccurrences(of: "small cat", with: "small **cat**")
        XCTAssertEqual(session.text, written)
        XCTAssertEqual(session.viewMode, .reading)
        XCTAssertTrue(texts(in: window).allSatisfy { text in text.model.selectedRange == nil }, "The selection has gone, so that the change is seen")
        try await waitUntil("the file is written") { (try? String(contentsOf: vault.appendingPathComponent("Dogs.md"), encoding: .utf8)) == written }
    }

    /// The reading view of a session's note, as its pane shows it.
    private struct ShownNote: View {
        let session: MarkdownSession, index: VaultIndex, folder: URL
        var body: some View {
            MarkdownPreview(source: session.text, path: session.path, root: folder, index: index, configuration: ReadingConfiguration(),
                            headingScrollRequest: .constant(nil), handledScrollToken: .constant(nil), navigate: { _, _ in }, openPDF: { _, _ in },
                            updateProperties: nil, savedPosition: session.readingPosition,
                            selectionEditing: ReadingSelectionEditing(noteText: { session.text }, chosenHighlightColor: { nil },
                                                                      format: { command, range in session.format(command, at: range) }))
        }
    }

    /// The blocks are numbered anew when the note is drawn again, and the menu's words were then looked for in another block.
    func testAMenuOpenWhileAnotherWindowWritesAboveFormatsItsOwnWords() async throws {
        let note = "# Dogs\n\nA lazy dog sleeps.\n\n# Foxes\n\nA lazy fox runs.\n"
        let folder = try TemporaryVault.make(prefix: "ReadingMenuMac", files: ["Animals.md": note], for: self).root
        let store = VaultStore(root: folder), path = try VaultPath("Animals.md")
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        let index = try VaultIndex(databaseURL: folder.appendingPathComponent("index.sqlite"))
        let window = try ReleaseVaultWindow.show(ShownNote(session: session, index: index, folder: folder), for: self)
        let bold = try await openItem(["Format", "Bold"], forWord: "lazy", ofTextWith: "A lazy fox", in: window)
        let added = "# Cats\n\nA cat purrs.\n\n"
        session.apply(MarkdownTextEdit(range: NSRange(location: 0, length: 0), replacement: added, selectionAfter: NSRange(location: 0, length: 0)))
        try await waitUntil("the note is drawn again") {
            window.layoutIfNeeded()
            return self.texts(in: window).contains { text in self.wholeText(of: text).contains("A cat purrs") }
        }
        bold.menu.performActionForItem(at: bold.index)
        XCTAssertEqual(session.text, added + note.replacingOccurrences(of: "lazy fox", with: "**lazy** fox"))
    }

    /// Double-clicks the word, opens its menu with a right click and chooses the item under `titles`.
    private func choose(_ titles: [String], forWord word: String, ofTextWith surroundings: String, in window: NSWindow) async throws {
        let item = try await openItem(titles, forWord: word, ofTextWith: surroundings, in: window)
        item.menu.performActionForItem(at: item.index)
    }

    /// The item under `titles` in the menu a right click on the double-clicked word opens.
    private func openItem(_ titles: [String], forWord word: String, ofTextWith surroundings: String, in window: NSWindow) async throws -> (menu: NSMenu, index: Int) {
        var opened: NSMenu?
        try await waitUntil("the menu of \(word) has \(titles[0])", timeoutSeconds: 20) {
            window.layoutIfNeeded()
            guard let text = self.texts(in: window).first(where: { text in self.wholeText(of: text).contains(surroundings) }),
                  let point = self.point(on: word, of: text) else { return false }
            text.mouseDown(with: try self.click(.leftMouseDown, count: 2, at: point, of: text, in: window))
            opened = text.menu(for: try self.click(.rightMouseDown, count: 1, at: point, of: text, in: window))
            return opened?.items.contains { item in item.title == titles[0] } == true
        }
        var menu = try XCTUnwrap(opened)
        for title in titles.dropLast() { menu = try XCTUnwrap(menu.items.first { item in item.title == title }?.submenu, title) }
        menu.update()
        return (menu, try XCTUnwrap(menu.items.firstIndex { item in item.title == titles.last }, "\(menu.items.map(\.title))"))
    }

    private func texts(in window: NSWindow) -> [NSTextInteractionView] {
        func found(in view: NSView) -> [NSTextInteractionView] {
            ((view as? NSTextInteractionView).map { text in [text] } ?? []) + view.subviews.flatMap(found)
        }
        return window.contentView.map(found)?.filter { text in text.model.hasText && !text.isHiddenOrHasHiddenAncestor } ?? []
    }

    private func wholeText(of text: NSTextInteractionView) -> String {
        text.model.text(in: TextRange(start: text.model.startPosition, end: text.model.endPosition))
    }

    /// A point of the text at which a double click selects `word`.
    private func point(on word: String, of text: NSTextInteractionView) -> CGPoint? {
        for y in stride(from: CGFloat(4), to: text.bounds.height, by: 6) {
            for x in stride(from: CGFloat(2), to: text.bounds.width, by: 6) {
                let point = CGPoint(x: x, y: y)
                if let position = text.model.closestPosition(to: point), let range = text.model.wordRange(for: position), text.model.text(in: range) == word {
                    return point
                }
            }
        }
        return nil
    }

    private func click(_ type: NSEvent.EventType, count: Int, at point: CGPoint, of text: NSTextInteractionView, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: text.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: count, pressure: 1))
    }
}
#endif
