/**
 * File: ToolbarAcrossSplitHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Hosted test of an iPad window's toolbar as a split opens: a note's buttons stay in the bar while the new
 *              side reads its file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Seen in the iPad simulator on 2026-12-24: Split Right took Draw, the view control and Inspector out of the bar for about
/// a fifth of a second, until the new side had its note (HUNT-1255). Nothing here plays sound.
@MainActor
final class ToolbarAcrossSplitHostedTests: SettingsHostedTestCase {
    func testANotesToolbarStaysWhileTheNewSideReadsItsFile() async throws {
        guard !isPhone else { return }
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        let vault = try TemporaryVault.make(prefix: "ToolbarAcrossSplit", files: ["Filters.md": "# Filters\n\nA filter lets some frequencies through.\n"], for: self)
        try await workspace.openFolderAsVault(vault.root)
        await workspace.open(try VaultPath("Filters.md"))
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 1_194, height: 834), horizontalSizeClass: .regular)
        try await requireBarItem(titled: "Inspector", in: controller, "the note's Inspector button is in the bar")

        workspace.splitRight()
        let newTab = workspace.layout.focusedGroup.activeTab
        XCTAssertEqual(newTab.path?.rawValue, "Filters.md", "Split Right shows the note on the new side")
        XCTAssertNil(workspace.document(for: newTab.id).loadedPath, "The new side has not read its file yet")

        var looksWhileLoading = 0, looksOnceLoaded = 0, looksWithoutTheButton = 0
        try await waitUntil("the new side has its note and the bar has been watched", timeoutSeconds: 15, pollingIntervalSeconds: 0.002) {
            if self.barItem(titled: "Inspector", in: controller) == nil { looksWithoutTheButton += 1 }
            if workspace.document(for: newTab.id).loadedPath == nil { looksWhileLoading += 1 } else { looksOnceLoaded += 1 }
            return looksOnceLoaded >= 60
        }
        XCTAssertEqual(looksWithoutTheButton, 0, "of \(looksWhileLoading) looks while the side loaded and \(looksOnceLoaded) after")
    }
}
#endif
