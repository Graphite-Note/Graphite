/**
 * File: MacVaultSwitchToolbarInAppHostedTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: The running Mac app's window has each toolbar control once when its vault changes after a command was run from
 *              the command palette.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import GraphiteCore
@testable import GraphiteUI

/// Each vault the window had shown left its controls in the toolbar beside the new ones, once a command had been run from the
/// palette with Return. The key has to come through the application's own events: given to the window directly, it left none.
/// Runs only with `TEST_RUNNER_GRAPHITE_MAC_VAULT_SWITCH=1` in xcodebuild's environment, as it takes over the app's own window.
@MainActor
final class MacVaultSwitchToolbarInAppHostedTests: XCTestCase {
    static let switchVariable = "GRAPHITE_MAC_VAULT_SWITCH"

    func testEachControlIsThereOnceInTheNextVaultAfterACommandFromThePalette() async throws {
        guard ProcessInfo.processInfo.environment[Self.switchVariable] != nil else { return }
        let window = try XCTUnwrap(AppSceneWindow.workspaceWindow(), "the app's own window")
        let workspace = try XCTUnwrap(AppSceneWindow.workspace(of: window), "the workspace of the app's own window")
        window.setContentSize(NSSize(width: 1_280, height: 860))
        window.makeKey()
        let first = try TemporaryVault.make(prefix: "VaultSwitchFirst", files: ["Note.md": "# Note\n"], for: self).root
        let second = try TemporaryVault.make(prefix: "VaultSwitchSecond", for: self).root
        try await workspace.openFolderAsVault(first)
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        try await waitUntil("the note's controls are in the toolbar", timeoutSeconds: 20) { Self.labels(in: window).contains("Format") }

        try await runFromThePalette("Open another vault", in: window)
        try await waitUntil("the command opened the list of vaults", timeoutSeconds: 20) { workspace.isVaultManagerPresented }
        for (vault, hasNote) in [(second, false), (first, true), (second, false), (first, true)] {
            try await workspace.openFolderAsVault(vault)
            workspace.isVaultManagerPresented = false
            try await waitUntil("the toolbar is the one of \(vault.lastPathComponent)", timeoutSeconds: 20) { Self.labels(in: window).contains("Format") == hasNote }
            try await expectThroughout(seconds: 2)
            let labels = Self.labels(in: window)
            XCTAssertEqual(labels.count, Set(labels).count, "Each control once: \(labels.joined(separator: ", "))")
        }
    }

    private func runFromThePalette(_ command: String, in window: NSWindow) async throws {
        let menuBar = try XCTUnwrap(NSApp.mainMenu)
        MacMenuBarItems.fill(menuBar)
        let item = try XCTUnwrap(Self.item(titled: "Command Palette…", in: menuBar))
        let menu = try XCTUnwrap(item.menu)
        menu.performActionForItem(at: menu.index(of: item))
        try await waitUntil("the palette's field has the keys", timeoutSeconds: 20) { (window.firstResponder as? NSTextView)?.isFieldEditor == true }
        let field = try XCTUnwrap(window.firstResponder as? NSTextView)
        field.insertText(command, replacementRange: field.selectedRange())
        try await expectThroughout(seconds: 1)
        NSApp.postEvent(try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                                       isARepeat: false, keyCode: 36)), atStart: false)
    }

    private static func item(titled title: String, in menu: NSMenu) -> NSMenuItem? {
        menu.update()
        for item in menu.items {
            if item.title == title { return item }
            if let submenu = item.submenu, let found = Self.item(titled: title, in: submenu) { return found }
        }
        return nil
    }

    private static func labels(in window: NSWindow) -> [String] {
        window.layoutIfNeeded()
        return (window.toolbar?.items ?? []).map(\.label).filter { label in !label.isEmpty }
    }
}
#endif
