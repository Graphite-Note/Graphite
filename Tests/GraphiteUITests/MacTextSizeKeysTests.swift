/**
 * File: MacTextSizeKeysTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: On the Mac, ⌘+, ⌘– and ⌘0 change the notes' text size in every vault, with Quick Font Size Adjustment on
 *              or off, and are the only way: no pinch or Control-scroll. A chosen interface font has the system font's
 *              sizes.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-12: a trackpad pinch or a Control-scroll over a note changed its size while reading, and ⌘+ and ⌘– did
/// nothing in a vault where Quick Font Size Adjustment was off, Obsidian's default.
@MainActor
final class MacTextSizeKeysTests: XCTestCase {
    func testTheKeysChangeTheSizeWithQuickAdjustmentOff() async throws {
        let vault = try TemporaryVault.make(prefix: "MacTextSizeKeys", for: self).root
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        XCTAssertFalse(workspace.appearance.offersTextSizeKeys, "No vault, no size to change.")
        try await workspace.openFolderAsVault(vault)
        XCTAssertFalse(workspace.appearance.settings.adjustsFontSizeQuickly, "Obsidian's default.")
        XCTAssertTrue(workspace.appearance.offersTextSizeKeys, "⌘+, ⌘– and ⌘0 are in the View menu.")

        let before = workspace.appearance.baseFontSize
        workspace.appearance.adjustBaseFontSize(bySteps: 1)
        XCTAssertEqual(workspace.appearance.baseFontSize, before + 1)
        workspace.appearance.resetBaseFontSize()
        XCTAssertEqual(workspace.appearance.baseFontSize, before)
    }

    func testSettingsTellTheMacsKeysAndNoPinch() {
        let summary = SettingsDevice.mac.quickFontSizeAdjustmentSummary
        XCTAssertTrue(summary.contains("⌘+") && summary.contains("⌘0"))
        XCTAssertFalse(summary.localizedCaseInsensitiveContains("pinch") || summary.contains("Control"))
    }

    /// An installed font of Settings › Appearance › Interface Font takes the system font's place in tabs, lists and the
    /// inspector, and was drawn there at the iPad's sizes: 17 points where the Mac's own text is 13.
    func testAChosenInterfaceFontIsAsLargeAsTheMacsOwn() {
        let systemStyles: [(style: Font.TextStyle, systemStyle: NSFont.TextStyle)] = [
            (.largeTitle, .largeTitle), (.title, .title1), (.title2, .title2), (.title3, .title3), (.headline, .headline), (.body, .body),
            (.callout, .callout), (.subheadline, .subheadline), (.footnote, .footnote), (.caption, .caption1), (.caption2, .caption2),
        ]
        for (style, systemStyle) in systemStyles {
            XCTAssertEqual(NoteTypography.defaultPointSize(of: style), NSFont.preferredFont(forTextStyle: systemStyle).pointSize, "\(style)")
        }
    }
}
#endif
