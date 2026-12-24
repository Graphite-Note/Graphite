/**
 * File: EditorLinkMenuMacTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: A Mac note's right-click menu on a link opens and copies it instead of adding a link, and ⌥↩, ⌘↩ and ⌥⌘↩
 *              follow the link at the cursor, as in Obsidian.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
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
        editorActions.otherSideTitle = { "Open to the Left" }
        guard case .group(let entries)? = EditorContextMenuContent.entries(actions: actions, editorActions: editorActions).first?.content else { return [] }
        return entries
    }

    func testOnANoteLinkTheMenuOpensItWhereChosenAndAddsNoLink() throws {
        var opened: [(String, TabPlacement)] = []
        let entries = firstGroupEntries(text: "See [[Fourier series|series]] here\n", cursorAfter: "Fourier") { target, placement in opened.append((target, placement)) }
        XCTAssertEqual(entries.map(\.title), ["Open Link", "Open in New Tab", "Open to the Left", "Open in New Window", "Copy Link"],
                       "From a note on the right.")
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

    private func mouseEvent(_ type: NSEvent.EventType, atFraction fraction: CGFloat, ofCharacterAt location: Int, modifiers: NSEvent.ModifierFlags = [],
                            in textView: NSTextView) throws -> NSEvent {
        let window = try XCTUnwrap(textView.window)
        let rect = window.convertFromScreen(textView.firstRect(forCharacterRange: NSRange(location: location, length: 1), actualRange: nil))
        return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: rect.minX + rect.width * fraction, y: rect.midY), modifierFlags: modifiers,
                                                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// The nearest place to insert at from there is just past the selection, so the menu opened on nothing (HUNT-487).
    func testARightClickOnTheRightHalfOfTheSelectionsLastLetterKeepsTheSelection() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "Some words here\n")
        fixture = editor
        let words = NSRange(location: 5, length: 5)
        editor.textView.setSelectedRange(words)
        editor.textView.moveCursorForMenu(of: try mouseEvent(.rightMouseDown, atFraction: 0.8, ofCharacterAt: 9, in: editor.textView))
        XCTAssertEqual(editor.textView.selectedRange(), words)
        editor.textView.moveCursorForMenu(of: try mouseEvent(.rightMouseDown, atFraction: 0.2, ofCharacterAt: 12, in: editor.textView))
        XCTAssertEqual(editor.textView.selectedRange(), NSRange(location: 12, length: 0), "Outside it the cursor goes to the click, as before.")
    }

    /// The menu's Bold and its neighbours change every piece, so a click on any of them keeps them all.
    func testARightClickOnTheSecondPieceOfASelectionKeepsBothPieces() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "Some words here\n")
        fixture = editor
        let pieces = [NSRange(location: 0, length: 4), NSRange(location: 11, length: 4)].map { piece in NSValue(range: piece) }
        editor.textView.selectedRanges = pieces
        editor.textView.moveCursorForMenu(of: try mouseEvent(.rightMouseDown, atFraction: 0.2, ofCharacterAt: 12, in: editor.textView))
        XCTAssertEqual(editor.textView.selectedRanges, pieces)
        editor.textView.moveCursorForMenu(of: try mouseEvent(.rightMouseDown, atFraction: 0.2, ofCharacterAt: 7, in: editor.textView))
        XCTAssertEqual(editor.textView.selectedRange(), NSRange(location: 7, length: 0), "Between the pieces the cursor goes to the click.")
    }

    /// Shift-click opened the link or ticked the box instead of selecting up to it (HUNT-488).
    func testShiftClickOnALinkExtendsTheSelectionAndCommandShiftClickStillFollows() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "Some words here\n")
        fixture = editor
        let textView = editor.textView
        textView.isClickTarget = { _ in true }
        XCTAssertTrue(textView.takesClickOnTarget(try mouseEvent(.leftMouseDown, atFraction: 0.2, ofCharacterAt: 6, in: textView)))
        XCTAssertFalse(textView.takesClickOnTarget(try mouseEvent(.leftMouseDown, atFraction: 0.2, ofCharacterAt: 6, modifiers: .shift, in: textView)))
        XCTAssertTrue(textView.takesClickOnTarget(try mouseEvent(.leftMouseDown, atFraction: 0.2, ofCharacterAt: 6, modifiers: [.command, .shift], in: textView)))
    }

    /// A plugin's entry named NSObject's `performSelector:`, which raises when a menu item calls it (HUNT-605).
    func testAPluginsEntryRunsWhenChosenAndADisabledOneStaysDisabled() {
        // NSMenu runs an item's action only once the application exists; run alone, no earlier test had made it.
        _ = NSApplication.shared
        var chosen: [String] = []
        let menu = NSMenu()
        for (position, title) in ["Shout", "Whisper"].enumerated() {
            let item = CommunityPluginMenuRequest.Item(id: position, title: title, isDisabled: title == "Whisper", isWarning: false, isChecked: false)
            menu.addItem(CommunityPluginMenuItemAction.menuItem(for: item) { chosen.append(title) })
        }
        menu.update()
        XCTAssertEqual(menu.items.map(\.isEnabled), [true, false])
        XCTAssertEqual(menu.items.map { item in item.action.map(NSStringFromSelector) }, ["runPluginMenuItem:", "runPluginMenuItem:"])
        menu.performActionForItem(at: 0)
        XCTAssertEqual(chosen, ["Shout"])
    }

    /// The colour panel stays open when another note is opened, and went on colouring the first, out of sight (HUNT-489).
    func testAColourChosenLaterChangesTheNoteOnlyWhileItIsShown() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "Some words here\n")
        fixture = editor
        let session = editor.coordinator.session
        let red = EditorCommand.textColor(hex: "#ff0000", paletteHexByName: [:])
        session.selection = NSRange(location: 5, length: 5)
        // The editor of a note taken off the screen lets go of its session.
        session.isEditorAttached = false
        session.applyWhileShown(red, indentUnit: "\t", tabSize: 4)
        XCTAssertEqual(session.text, "Some words here\n")
        session.isEditorAttached = true
        session.applyWhileShown(red, indentUnit: "\t", tabSize: 4)
        XCTAssertNotNil(session.pendingInsertion, "Shown, the note is coloured through its editor.")
    }
}
#endif
