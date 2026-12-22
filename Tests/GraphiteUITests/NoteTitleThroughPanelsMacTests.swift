/**
 * File: NoteTitleThroughPanelsMacTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: A note at its very top in the Mac's Live Preview keeps its title in view as the sidebar and the
 *              inspector beside it close and open, in a whole window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// HUNT-447, seen 2026-12-21: about a third of a second after a panel closed, the title was scrolled off and "Properties"
/// was at the top. The panels' split view ends a live resize then, which only a whole window shows.
@MainActor
final class NoteTitleThroughPanelsMacTests: XCTestCase {
    func testTheTitleStaysWhereItIsAsPanelsCloseAndOpen() async throws {
        let paragraphs = (0..<80).map { index in
            "Paragraph \(index) of ordinary words, long enough to wrap over several lines at the widths this window gives the editor, and a little more."
        }
        let text = "---\ncourse: Signals\nweek: 1\n---\n# Sampling\n\n" + paragraphs.joined(separator: "\n\n")
        let vault = try TemporaryVault.make(prefix: "TitleThroughPanels", files: ["Week 1.md": text], for: self).root
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Week 1.md"), placement: .currentTab)
        try XCTUnwrap(workspace.markdownSession).viewMode = .livePreview
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        try await waitUntil("the note's editor has its title") { Self.firstView(MarkdownMacTextView.self, in: window)?.inlineTitleLabel != nil }
        let editor = try XCTUnwrap(Self.firstView(MarkdownMacTextView.self, in: window))
        try await waitUntil("the note is laid out under its title") { editor.textContainerOrigin.y > 60 && editor.visibleRect.minY == 0 }
        let splitView = try XCTUnwrap(Self.firstView(NSSplitView.self, in: window))
        let splitViewController = try XCTUnwrap(splitView.delegate as? NSSplitViewController)

        // At the very top, then with the title partly scrolled off.
        for offset: CGFloat in [0, 20] {
            editor.scroll(NSPoint(x: 0, y: offset))
            for (panel, change) in Self.changesOfPanels {
                try await move(panel, change, beside: editor, in: window, splitViewController)
                XCTAssertEqual(editor.visibleRect.minY, offset, accuracy: 1, "The title is where it was after the \(panel)'s \(change) change.")
            }
        }
    }

    private static let changesOfPanels = [("sidebar", "first"), ("sidebar", "second"), ("inspector", "first"), ("inspector", "second")]

    private func move(_ panel: String, _ change: String, beside editor: MarkdownMacTextView, in window: NSWindow,
                      _ splitViewController: NSSplitViewController) async throws {
        let widthBefore = editor.frame.width
        if panel == "sidebar" { splitViewController.toggleSidebar(nil) } else { try Self.toggleInspector(of: window) }
        // The width changes only inside the panel's animation, which the split view ends as a live resize.
        try await waitUntil("the \(panel)'s \(change) change") { editor.frame.width != widthBefore && !editor.inLiveResize }
    }

    private static func toggleInspector(of window: NSWindow) throws {
        let item = try XCTUnwrap(window.toolbar?.items.first { item in item.label == "Inspector" }?.menuFormRepresentation)
        NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item)
    }

    private static func firstView<Found: NSView>(_ type: Found.Type, in window: NSWindow) -> Found? {
        var views = [window.contentView].compactMap { $0 }
        while let view = views.popLast() {
            if let found = view as? Found { return found }
            views.append(contentsOf: view.subviews)
        }
        return nil
    }
}
#endif
