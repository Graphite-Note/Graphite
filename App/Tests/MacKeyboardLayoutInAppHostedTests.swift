/**
 * File: MacKeyboardLayoutInAppHostedTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: Shortcuts on the Swiss French layout inside the running Mac app: the menu bar's keys, the Keyboard Shortcuts page, the
 *              editor and recording, with key events as that layout sends them.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import Carbon
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The Mac check of `Docs/Keyboard-shortcuts-settings-todo.md`, "Later: keyboard layouts", inside the app. Runs only with
/// `TEST_RUNNER_GRAPHITE_MAC_KEYBOARD_LAYOUT` set to a folder in xcodebuild's environment, where it writes notes and pictures, and only
/// while the app's keyboard layout is Swiss French. The Mac's own input sources are never changed for it: the run gives the app
/// `scripts/keyboard-layout-for-one-app.c` (see there), so that only this process reads Swiss French as the current layout,
/// and macOS fits the menu bar's key equivalents to it as it does on a Swiss French keyboard.
@MainActor
final class MacKeyboardLayoutInAppHostedTests: XCTestCase {
    static let switchVariable = "GRAPHITE_MAC_KEYBOARD_LAYOUT"
    private var outputFolder: URL?
    private var notes: [String] = []

    func testShortcutsOnTheSwissFrenchLayout() async throws {
        guard try start() else { return }
        let layoutIdentifier = Self.currentLayoutIdentifier()
        try note("current keyboard layout: \(layoutIdentifier ?? "none")")
        XCTAssertEqual(layoutIdentifier, "com.apple.keylayout.SwissFrench", "The run gives the app the Swiss French layout.")

        // The menu bar, as macOS fitted it to the layout once the app launched.
        try await waitUntil("the menu bar is built", timeoutSeconds: 30) { NSApp.mainMenu?.item(withTitle: "Go") != nil }
        try MacMenuBarItems.fill(XCTUnwrap(NSApp.mainMenu))
        let menuBar = MenuBarKeyEquivalents.combinationsByTitle(in: NSApp.mainMenu)
        for title in ["Back", "Forward", "Show All Tabs", "Increase Font Size", "Decrease Font Size", "Settings…", "New Note", "Bold"] {
            try note("menu bar \(title): \(menuBar[title]?.symbols ?? "none")")
        }
        XCTAssertEqual(menuBar["Back"], KeyCombination(.command, .character("É")), "macOS gives Back's ⌘[ the key ⌘é.")
        XCTAssertEqual(menuBar["Forward"], KeyCombination(.command, .character("À")), "macOS gives Forward's ⌘] the key ⌘à.")
        let backItem = Self.menuItem(titled: "Back", in: NSApp.mainMenu)
        try note("Back allows automatic localization: \(backItem?.allowsAutomaticKeyEquivalentLocalization == true)")

        // The vault and its window, with the Keyboard Shortcuts page's rows built from the live menu bar.
        let (window, workspace) = try await openWindow()
        let page = KeyboardShortcutsPageContent(table: workspace.keyboardShortcuts.table(pluginCommands: []), platform: .macOS, pluginCommands: [],
                                                pluginName: { _ in nil }, isCorePluginEnabled: { _ in true }, systemSettingsShortcuts: [:],
                                                menuBarShortcuts: menuBar)
        let rows = page.sections(matching: "").flatMap(\.rows)
        for row in rows where row.keyboardLayoutCombination != nil || [GraphiteCommand.toggleComment.identifier].contains(row.id) {
            try note("page row \(row.title): \(row.combinations.map(\.symbols)) on this keyboard \(row.keyboardLayoutCombination?.symbols ?? "-")")
        }
        XCTAssertEqual(rows.first { row in row.id == GraphiteCommand.goBack.identifier }?.keyboardLayoutCombination, KeyCombination(.command, .character("É")))
        try writePicture("keyboard shortcuts page", of: try showPage(workspace: workspace, menuBar: menuBar))

        // The editor: ⌘/ (Toggle comment) typed as the layout types "/", ⇧⌘7.
        let session = try await openNote("Swiss keys.md", in: workspace)
        let textView = try await editor(in: window)
        window.makeFirstResponder(textView)
        let wordRange = (session.text as NSString).range(of: "comment me")
        textView.setSelectedRange(wordRange)
        try await pressKey(keyCode: 26, modifiers: [.command, .shift], in: window)
        try note("after ⇧⌘7 on \"comment me\": \(session.text.debugDescription)")
        XCTAssertTrue(session.text.contains("%%comment me%%"), "⇧⌘7 toggled the comment")
        try writePicture("editor after shift command 7", of: window)

        // Recording: keys are read by the key typed without modifiers, as Obsidian records them.
        let presses: [(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, expected: KeyCombination)] = [
            (41, [.command], KeyCombination(.command, .character("É"))),
            (26, [.command, .shift], KeyCombination([.command, .shift], .character("7"))),
            (23, [.command, .option], KeyCombination([.command, .option], .character("5")))]
        for (keyCode, modifiers, expected) in presses {
            let recorded = try record(keyCode: keyCode, modifiers: modifiers)
            try note("recorded key \(keyCode) with \(modifiers.rawValue): \(recorded?.symbols ?? "nothing")")
            XCTAssertEqual(recorded, expected)
        }
    }

    // MARK: The layout

    /// The input source identifier of the layout this process reads as the current one.
    private static func currentLayoutIdentifier() -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    /// The characters the Swiss French layout types for a key with modifiers, from the layout's own table.
    private static func swissFrenchCharacters(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) throws -> String {
        let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.SwissFrench"] as CFDictionary
        let sources = try XCTUnwrap(TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource])
        let source = try XCTUnwrap(sources.first)
        let layoutData = Unmanaged<CFData>.fromOpaque(try XCTUnwrap(TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData))).takeUnretainedValue()
        var carbonModifiers: UInt32 = 0
        if modifiers.contains(.shift) { carbonModifiers |= UInt32(shiftKey) }
        if modifiers.contains(.option) { carbonModifiers |= UInt32(optionKey) }
        if modifiers.contains(.command) { carbonModifiers |= UInt32(cmdKey) }
        var deadKeyState: UInt32 = 0
        var characters = [UniChar](repeating: 0, count: 8)
        var length = 0
        let status = CFDataGetBytePtr(layoutData).withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) { layout in
            UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDown), (carbonModifiers >> 8) & 0xFF, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState, characters.count, &length, &characters)
        }
        XCTAssertEqual(status, noErr)
        return String(utf16CodeUnits: characters, count: length)
    }

    /// A key press as the Swiss French layout sends it: its characters with the modifiers, and without all but ⇧.
    private static func swissFrenchKeyEvent(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, windowNumber: Int) throws -> NSEvent {
        let characters = try swissFrenchCharacters(keyCode: keyCode, modifiers: modifiers)
        let charactersIgnoringModifiers = try swissFrenchCharacters(keyCode: keyCode, modifiers: modifiers.intersection(.shift))
        return try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: windowNumber, context: nil, characters: characters,
                                              charactersIgnoringModifiers: charactersIgnoringModifiers, isARepeat: false, keyCode: keyCode))
    }

    // MARK: Setting up

    private func start() throws -> Bool {
        // Returns rather than skipping: the suites' skip count may not rise (FR-93), and this is not a missing capability.
        guard let outputPath = ProcessInfo.processInfo.environment[Self.switchVariable] else { return false }
        let folder = URL(fileURLWithPath: outputPath, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        outputFolder = folder
        return true
    }

    private static func menuItem(titled title: String, in menu: NSMenu?) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.title == title { return item }
            if let found = menuItem(titled: title, in: item.submenu) { return found }
        }
        return nil
    }

    private func openWindow() async throws -> (NSWindow, WorkspaceModel) {
        let vaultRoot = try TemporaryVault.make(prefix: "MacKeyboardLayoutInApp", for: self).root
        try Data("# Swiss keys\n\nPlease comment me.\n".utf8).write(to: vaultRoot.appendingPathComponent("Swiss keys.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vaultRoot)
        try await waitUntil("the vault is indexed", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        window.makeKey()
        return (window, workspace)
    }

    private func showPage(workspace: WorkspaceModel, menuBar: [String: KeyCombination]) throws -> NSWindow {
        let page = KeyboardShortcutsSettingsPage(shortcuts: workspace.keyboardShortcuts, pluginCommands: [], pluginName: { _ in nil },
                                                 isCorePluginEnabled: { _ in true }, systemSettingsShortcuts: [:], menuBarShortcuts: menuBar,
                                                 isVaultOpen: true) { _ in }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 5000), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: page.frame(width: 700, height: 5000))
        addTeardownBlock { @MainActor in window.contentView = nil; window.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date.now.addingTimeInterval(1))
        return window
    }

    private func openNote(_ name: String, in workspace: WorkspaceModel) async throws -> MarkdownSession {
        _ = await workspace.open(try VaultPath(name), placement: .currentTab)
        try await waitUntil("the note is open", timeoutSeconds: 20) { workspace.markdownSession != nil }
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .source
        return session
    }

    private func editor(in window: NSWindow) async throws -> MarkdownMacTextView {
        let root = try XCTUnwrap(window.contentView)
        try await waitUntil("the note's editor is shown", timeoutSeconds: 20) { ReleaseVaultViews.noteTextView(in: root) != nil }
        try await settle(window)
        return try XCTUnwrap(ReleaseVaultViews.noteTextView(in: root))
    }

    private func settle(_ window: NSWindow) async throws {
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: 20).measure({}, until: { true })
    }

    // MARK: Keys

    private func pressKey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, in window: NSWindow) async throws {
        NSApp.postEvent(try Self.swissFrenchKeyEvent(keyCode: keyCode, modifiers: modifiers, windowNumber: window.windowNumber), atStart: false)
        try await settle(window)
    }

    /// What the shortcut recorder reads from one Swiss French key press.
    private func record(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) throws -> KeyCombination? {
        var recorded: KeyCombination?
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let recorder = KeyPressCatcherView { recording in if case .recorded(let combination) = recording { recorded = combination } }
        window.contentView?.addSubview(recorder)
        _ = recorder.performKeyEquivalent(with: try Self.swissFrenchKeyEvent(keyCode: keyCode, modifiers: modifiers, windowNumber: window.windowNumber))
        window.contentView = nil
        return recorded
    }

    // MARK: Output

    private func note(_ line: String) throws {
        notes.append(line)
        try Data(notes.joined(separator: "\n").utf8).write(to: try XCTUnwrap(outputFolder).appendingPathComponent("notes.txt"))
    }

    private func writePicture(_ name: String, of window: NSWindow) throws {
        let pngData = try XCTUnwrap(ReleaseVaultWindow.screenshot(of: window))
        try pngData.write(to: try XCTUnwrap(outputFolder).appendingPathComponent(name + ".png"))
    }
}
#endif
