/**
 * File: InspectorRestsWhileClosedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: A closed right sidebar keeps what it shows and reads nothing; opened again, it shows the note as it is now.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class InspectorRestsWhileClosedTests: XCTestCase {
    func testAnOutlineOpenedAgainShowsTheHeadingsWrittenWhileItWasClosed() async throws {
        let vault = try TemporaryVault.make(prefix: "InspectorRestsWhileClosed", for: self).root
        try Data("# Note\n\n## First\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        workspace.sidePanels.inspectorPanel = .outline
        let sidebar = OpenedSidebar()
        let content = NSHostingView(rootView: SidebarOfANote(sidebar: sidebar, session: session, workspace: workspace).environment(\.accent, .blue))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 280, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = content
        addTeardownBlock { @MainActor in window.contentView = nil; window.close() }
        try await waitUntil("the outline lists the note's two headings") { window.layoutIfNeeded(); return Self.rowCount(in: content) >= 2 }
        let rowsBefore = Self.rowCount(in: content)

        sidebar.isOpen = false
        try await waitUntil("the sidebar is closed") { window.layoutIfNeeded(); return sidebar.isShownOpen == false }
        session.text = "# Note\n\n## First\n\n## Second\n\n## Third\n"
        XCTAssertEqual(Self.rowCount(in: content), rowsBefore, "It keeps what it showed.")

        sidebar.isOpen = true
        try await waitUntil("the outline lists the four headings the note has now") {
            window.layoutIfNeeded()
            return Self.rowCount(in: content) == rowsBefore + 2
        }
    }

    private static func rowCount(in view: NSView) -> Int {
        var views = [view]
        while let next = views.popLast() {
            if let table = next as? NSTableView { return table.numberOfRows }
            views.append(contentsOf: next.subviews)
        }
        return 0
    }
}

@MainActor @Observable
private final class OpenedSidebar {
    var isOpen = true
    @ObservationIgnored var isShownOpen = true
}

private struct SidebarOfANote: View {
    let sidebar: OpenedSidebar
    let session: MarkdownSession
    let workspace: WorkspaceModel

    var body: some View {
        sidebar.isShownOpen = sidebar.isOpen
        return NoteLinksInspector(session: session, workspace: workspace, isShown: sidebar.isOpen)
    }
}
#endif
