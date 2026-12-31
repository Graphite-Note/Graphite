/**
 * File: MacVaultSwitchBackTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A Mac window that goes to another vault and back has one of each toolbar control and its file list from the top.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class MacVaultSwitchBackTests: XCTestCase {
    /// Seen 2026-12-31: back in the first vault, the tree was asked for the open file's row before it had a height, which cut
    /// that row at the list's top edge and left the rows before it out of sight.
    func testTheFileListShowsTheOpenFileAmongTheOthersBackFromAnotherVault() async throws {
        // The last list has room for all its rows.
        for (openName, noteCount, expectedPlace) in [("Note 90.md", 90, "end"), ("Note 01.md", 90, "top"), ("Note 45.md", 90, "middle"), ("Note 11.md", 12, "top")] {
            let names = Self.names(noteCount)
            let (workspace, window, first, second) = try await openWindow(showing: openName, among: names)
            try await workspace.openFolderAsVault(second)
            try await waitUntil("the other vault has no file list") { Self.outline(in: window) == nil }
            try await workspace.openFolderAsVault(first)
            try await waitUntil("the file list has its rows") { Self.outline(in: window)?.numberOfRows == names.count }
            try await waitUntil("the file list has been laid out, and nothing waits to be shown") {
                window.layoutIfNeeded()
                return (Self.outline(in: window)?.visibleRect.height ?? 0) > 0 && workspace.fileRevealRequest == nil
            }
            let outline = try XCTUnwrap(Self.outline(in: window)), clipView = try XCTUnwrap(outline.enclosingScrollView?.contentView)
            let row = try XCTUnwrap(names.firstIndex(of: openName))
            try await waitUntil("\(openName) is in sight") { clipView.bounds.contains(outline.rect(ofRow: row)) }
            try await expectThroughout(seconds: 0.5, "\(openName) stays in sight") { clipView.bounds.contains(outline.rect(ofRow: row)) }
            let shown = clipView.bounds
            switch expectedPlace {
            case "end": XCTAssertEqual(shown.maxY, outline.bounds.maxY, accuracy: 1, "\(openName): the list ends at the window's foot.")
            case "top": XCTAssertEqual(shown.minY, 0, accuracy: 1, "\(openName): the list starts at its top.")
            default: XCTAssertEqual(shown.midY, outline.rect(ofRow: row).midY, accuracy: outline.rect(ofRow: row).height, "In the middle, give or take a row.")
            }
        }
    }

    /// The controls that stayed from the vault just left were only seen in the app's own window, after a command from the palette
    /// (`MacVaultSwitchToolbarInAppHostedTests`). This looks after a plain change of vaults.
    func testTheToolbarHasEachControlOnceBackFromAnotherVault() async throws {
        let (workspace, window, first, second) = try await openWindow(showing: "Note 01.md", among: Self.names(90))
        let controls = Self.labels(in: window).filter { label in UUID(uuidString: label) == nil }
        try await workspace.openFolderAsVault(second)
        try await waitUntil("the note's own controls have gone") { !Self.shows(["Format"], in: window) }
        try await expectThroughout(seconds: 0.5, "each control once in the other vault") { Self.hasEachControlOnce(window) }
        try await workspace.openFolderAsVault(first)
        try await waitUntil("the note's controls are back") { Self.shows(Set(controls), in: window) }
        try await expectThroughout(seconds: 0.5, "each control once back in the first vault") { Self.hasEachControlOnce(window) }
        XCTAssertEqual(Self.labels(in: window).filter { label in UUID(uuidString: label) == nil }, controls)
    }

    private static func names(_ count: Int) -> [String] { (1...count).map { number in String(format: "Note %02d.md", number) } }

    /// A window on a vault of these notes, and an empty vault to go to.
    private func openWindow(showing openName: String, among names: [String]) async throws -> (workspace: WorkspaceModel, window: NSWindow, first: URL, second: URL) {
        let files = Dictionary(uniqueKeysWithValues: names.map { name in (name, "# Note\n") })
        let first = try TemporaryVault.make(prefix: "SwitchBackFirst", files: files, for: self).root
        let second = try TemporaryVault.make(prefix: "SwitchBackSecond", for: self).root
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(first)
        await workspace.open(try VaultPath(openName), placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        window.setContentSize(NSSize(width: 1_200, height: 820))
        try await waitUntil("the note's controls are in the toolbar") { Self.shows(["New Note", "Back", "Forward", "Format", "More"], in: window) }
        try await waitUntil("the file list has its rows") { Self.outline(in: window)?.numberOfRows == names.count }
        return (workspace, window, first, second)
    }

    private static func hasEachControlOnce(_ window: NSWindow) -> Bool {
        window.layoutIfNeeded()
        let labels = labels(in: window)
        return Set(labels).count == labels.count
    }

    private static func shows(_ names: Set<String>, in window: NSWindow) -> Bool {
        window.layoutIfNeeded()
        return names.isSubset(of: labels(in: window))
    }

    private static func labels(in window: NSWindow) -> [String] {
        (window.toolbar?.items ?? []).map { item in item.label.isEmpty ? item.itemIdentifier.rawValue : item.label }
    }

    private static func outline(in window: NSWindow) -> FileTreeOutlineView? {
        var views = [window.contentView].compactMap { $0 }
        while let view = views.popLast() {
            if let outline = view as? FileTreeOutlineView { return outline }
            views.append(contentsOf: view.subviews)
        }
        return nil
    }
}
#endif
