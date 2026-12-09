/**
 * File: EditorLinkMenuMacTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: A Mac note's right-click menu on a link opens and copies it instead of adding a link, and ⌥↩, ⌘↩ and ⌥⌘↩
 *              follow the link at the cursor, as in Obsidian.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 09/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class EditorLinkMenuMacTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    private func firstGroupEntries(text: String, cursorAfter marker: String, opened: @escaping (String, TabPlacement) -> Void = { _, _ in })
        -> [EditorContextMenuEntry] {
        let source = text as NSString
        let cursor = source.range(of: marker).location + 1
        let actions = EditorContextMenuActions(run: { _ in }, noteState: { (source, NSRange(location: cursor, length: 0)) }, apply: { _ in },
                                               insertBlock: { _ in }, colors: nil, insertColor: { _, _ in }, linkToNote: {}, template: nil)
        var editorActions = EditorActions()
        editorActions.followLinkElsewhere = { target, _, placement in opened(target, placement) }
        guard case .group(let entries)? = EditorContextMenuContent.entries(actions: actions, editorActions: editorActions).first?.content else { return [] }
        return entries
    }

    func testOnANoteLinkTheMenuOpensItWhereChosenAndAddsNoLink() throws {
        var opened: [(String, TabPlacement)] = []
        let entries = firstGroupEntries(text: "See [[Fourier series|series]] here\n", cursorAfter: "Fourier") { target, placement in opened.append((target, placement)) }
        XCTAssertEqual(entries.map(\.title), ["Open Link", "Open in New Tab", "Open to the Right", "Open in New Window", "Copy Link"])
        for entry in entries.prefix(4) { if case .action(_, let perform) = entry.content { perform() } }
        XCTAssertEqual(opened.map(\.0), Array(repeating: "Fourier series", count: 4))
        XCTAssertEqual(opened.map(\.1), [.currentTab, .newTab, .otherGroup, .newWindow])
    }

    func testOnAWebLinkTheMenuOpensAndCopiesItAndInCodeALinkIsText() {
        XCTAssertEqual(firstGroupEntries(text: "A [site](https://example.com) link\n", cursorAfter: "site").map(\.title), ["Open Link", "Copy Link"])
        XCTAssertEqual(firstGroupEntries(text: "Code `[[Note]]` here\n", cursorAfter: "Note").map(\.title), ["Add Link", "Add External Link"])
        XCTAssertEqual(firstGroupEntries(text: "Plain words\n", cursorAfter: "Plain").map(\.title), ["Add Link", "Add External Link"])
    }

    func testTheLinkRightAfterTheCursorCountsAsWhereARightClickOnItsLastCharacterPutsIt() throws {
        let text = "See [[Note]] here" as NSString
        let link = try XCTUnwrap(EditorLinkAtCursor.link(around: NSMaxRange(text.range(of: "[[Note]]")), in: text))
        XCTAssertEqual(link.link, .note(target: "Note", isWiki: true))
        XCTAssertEqual(text.substring(with: link.range), "[[Note]]")
        XCTAssertNil(EditorLinkAtCursor.link(around: text.length, in: text))
    }

    func testOptionReturnAndCommandReturnFollowTheLinkAtTheCursorAndTypeElsewhere() async throws {
        let text = "Plain\n\nSee [[Target]] here\n"
        let editor = try await MacMarkdownEditorFixture(text: text)
        fixture = editor
        var followed: [String] = []
        var elsewhere: [TabPlacement] = []
        editor.coordinator.follow = { target, _ in followed.append(target) }
        editor.coordinator.actions.followLinkElsewhere = { _, _, placement in elsewhere.append(placement) }
        editor.textView.setSelectedRange(NSRange(location: (text as NSString).range(of: "Target").location + 2, length: 0))
        XCTAssertTrue(editor.coordinator.runKeyCommand(.followLink(.currentTab), in: editor.textView))
        XCTAssertTrue(editor.coordinator.runKeyCommand(.followLink(.newTab), in: editor.textView))
        XCTAssertEqual(followed, ["Target"])
        XCTAssertEqual(elsewhere, [.newTab])
        editor.textView.setSelectedRange(NSRange(location: 2, length: 0))
        XCTAssertFalse(editor.coordinator.runKeyCommand(.followLink(.currentTab), in: editor.textView), "Off a link the key types as usual.")
        for command in [GraphiteCommand.followLink, .openLinkInNewTab, .openLinkOnOtherSide] { XCTAssertTrue(command.isAvailable(on: .macOS)) }
    }
}
#endif
