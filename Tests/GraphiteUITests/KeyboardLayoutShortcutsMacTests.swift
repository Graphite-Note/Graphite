/**
 * File: KeyboardLayoutShortcutsMacTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: Shortcuts on a keyboard layout that types punctuation with ⇧ or ⌥ (Swiss French), and on one that types
 *              other letters without ⌘ (Russian): the editor, recording and the menu bar's keys.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Key presses as the Swiss French layout sends them, where `/` is typed ⇧7, `[` ⌥5 and `]` ⌥6
/// (`Docs/Keyboard-shortcuts-settings-todo.md`, "Later: keyboard layouts"). The 7 key (virtual key
/// 26) types "7" without modifiers on Swiss French and on U.S., so these events read the same on
/// either layout of the Mac running the tests.
@MainActor
final class KeyboardLayoutShortcutsMacTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?
    private var recorderWindow: NSWindow?

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        recorderWindow?.contentView = nil
        recorderWindow = nil
        try await super.tearDown()
    }

    /// ⇧⌘7 as Swiss French sends it: the key types "/" with ⇧.
    private func swissFrenchCommandSlash(windowNumber: Int) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: windowNumber,
                                       context: nil, characters: "/", charactersIgnoringModifiers: "/", isARepeat: false, keyCode: 26))
    }

    func testCommandSlashTypedAsShiftCommandSevenTogglesACommentInTheEditor() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "word")
        fixture = editor
        editor.window.makeFirstResponder(editor.textView)
        // The editor's update gives the text view its command owner; the fixture does not run it.
        editor.textView.keyCommandOwner = editor.coordinator
        editor.textView.setSelectedRange(NSRange(location: 0, length: 4))

        XCTAssertTrue(editor.textView.performKeyEquivalent(with: try swissFrenchCommandSlash(windowNumber: editor.window.windowNumber)),
                      "The editor takes ⇧⌘7, the keys that type ⌘/ on Swiss French.")
        XCTAssertEqual(editor.textView.string, "%%word%%")
    }

    func testShiftOnALetterDoesNotWidenAShortcut() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "word")
        fixture = editor
        editor.window.makeFirstResponder(editor.textView)
        editor.textView.keyCommandOwner = editor.coordinator
        editor.textView.setSelectedRange(NSRange(location: 0, length: 4))
        let shiftCommandB = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0,
                                                           windowNumber: editor.window.windowNumber, context: nil, characters: "B",
                                                           charactersIgnoringModifiers: "B", isARepeat: false, keyCode: 11))

        XCTAssertNil(KeyCombination(characterTypedWithShift: shiftCommandB), "⇧ only makes the letter a capital.")
        _ = editor.textView.performKeyEquivalent(with: shiftCommandB)
        XCTAssertEqual(editor.textView.string, "word", "⇧⌘B is not ⌘B's Toggle bold.")
    }

    func testCommandBTogglesBoldOnARussianLayout() async throws {
        let editor = try await MacMarkdownEditorFixture(text: "word")
        fixture = editor
        editor.window.makeFirstResponder(editor.textView)
        editor.textView.keyCommandOwner = editor.coordinator
        editor.textView.setSelectedRange(NSRange(location: 0, length: 4))

        XCTAssertTrue(editor.textView.performKeyEquivalent(with: RussianBKeyPress(modifiers: .command)))
        XCTAssertEqual(editor.textView.string, "**word**")
    }

    func testAKeyOfARussianLayoutIsReadAsTheMenuBarReadsIt() {
        for modifiers: NSEvent.ModifierFlags in [.command, .option, .control, [.command, .shift]] {
            let event = RussianBKeyPress(modifiers: modifiers)
            XCTAssertEqual(KeyCombination(event: event)?.key, .character("B"), "What is recorded, and what hotkeys.json holds.")
            XCTAssertEqual(KeyCombination.readings(of: event).map(\.key), [.character("B"), .character("И")],
                           "A shortcut recorded as ⌘И still answers.")
        }
        XCTAssertEqual(KeyCombination(event: RussianBKeyPress(modifiers: []))?.key, .character("И"), "Typing is the letter typed.")
        XCTAssertEqual(KeyCombination.readings(of: RussianBKeyPress(modifiers: [])).count, 1)
    }

    func testRecordingReadsShiftCommandSevenByItsKeyAsObsidianDoes() throws {
        var endings: [ShortcutRecording] = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        recorderWindow = window
        let recorder = KeyPressCatcherView { recording in endings.append(recording) }
        window.contentView?.addSubview(recorder)

        XCTAssertTrue(recorder.performKeyEquivalent(with: try swissFrenchCommandSlash(windowNumber: window.windowNumber)))
        guard case .recorded(let combination)? = endings.first else { return XCTFail("The press is recorded.") }
        XCTAssertEqual(combination, KeyCombination([.command, .shift], .character("7")))
        XCTAssertEqual(combination.obsidianModifierNames, ["Mod", "Shift"])
        XCTAssertEqual(combination.key.obsidianName, "7")
    }

    func testTheMenuBarsKeysAreReadAsAppKitHoldsThem() {
        let menuBar = NSMenu(title: "Main")
        let goMenu = NSMenu(title: "Go")
        let back = NSMenuItem(title: "Back", action: nil, keyEquivalent: "é")
        let showAllTabs = NSMenuItem(title: "Show All Tabs", action: nil, keyEquivalent: "$")
        showAllTabs.keyEquivalentModifierMask = [.command, .shift]
        let capital = NSMenuItem(title: "Capital", action: nil, keyEquivalent: "B")
        let arrow = NSMenuItem(title: "Arrow", action: nil, keyEquivalent: String(UnicodeScalar(UInt16(NSLeftArrowFunctionKey)).map(Character.init) ?? " "))
        for item in [back, showAllTabs, capital, arrow, NSMenuItem(title: "Plain", action: nil, keyEquivalent: "")] { goMenu.addItem(item) }
        let goItem = NSMenuItem(title: "Go", action: nil, keyEquivalent: "")
        goItem.submenu = goMenu
        menuBar.addItem(goItem)

        let combinations = MenuBarKeyEquivalents.combinationsByTitle(in: menuBar)
        XCTAssertEqual(combinations["Back"], KeyCombination(.command, .character("É")))
        XCTAssertEqual(combinations["Show All Tabs"], KeyCombination([.command, .shift], .character("$")))
        XCTAssertEqual(combinations["Capital"], KeyCombination([.command, .shift], .character("B")), "A capital holds ⇧.")
        XCTAssertNil(combinations["Arrow"], "Only keys that type a character are read.")
        XCTAssertNil(combinations["Plain"])
    }
}

/// The B key on macOS's Russian layout, which types "и", and "b" with ⌘ held.
private final class RussianBKeyPress: NSEvent {
    private let heldModifiers: NSEvent.ModifierFlags

    init(modifiers: NSEvent.ModifierFlags) {
        heldModifiers = modifiers
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var type: NSEvent.EventType { .keyDown }
    override var keyCode: UInt16 { 11 }
    override var modifierFlags: NSEvent.ModifierFlags { heldModifiers }
    override var characters: String? { characters(byApplyingModifiers: heldModifiers) }
    override var charactersIgnoringModifiers: String? { characters(byApplyingModifiers: heldModifiers.intersection(.shift)) }

    override func characters(byApplyingModifiers modifiers: NSEvent.ModifierFlags) -> String? {
        let letter = modifiers.contains(.command) ? "b" : "и"
        return modifiers.contains(.shift) ? letter.uppercased() : letter
    }
}
#endif
