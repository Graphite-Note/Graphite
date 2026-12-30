/**
 * File: SidebarExplanationsMacTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The explanations in the Mac's sidebar and inspector lists wrap in full, where the sidebar's list cut them
 *              to one line with an ellipsis.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-21 in a sidebar 320 points wide: the empty Bookmarks message and the calendar's question ended in "…" after
/// one line, as AppKit's sidebar list gives its rows one line of text.
@MainActor
final class SidebarExplanationsMacTests: XCTestCase {
    private static let sidebarWidth: CGFloat = 320

    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    func testTheEmptyBookmarksMessageWraps() throws {
        // 142 characters of body text, about 45 to a line.
        XCTAssertGreaterThan(try tallestRow(of: VaultBookmarksList(workspace: WorkspaceModel(), overview: VaultOverviewModel())), 3 * Self.bodyLineHeight)
    }

    func testTheEmptyPropertiesAndTagsMessagesWrap() async throws {
        let vault = try TemporaryVault.make(prefix: "SidebarExplanations", files: ["Note.md": "Words."], for: self).root
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is read") { workspace.indexScan.isIndexUsable }
        let overview = VaultOverviewModel()
        overview.hasLoadedProperties = true
        overview.hasLoadedTags = true

        XCTAssertGreaterThan(try tallestRow(of: VaultPropertiesList(workspace: workspace, overview: overview)), try heightOfARowOfOneLine())
        XCTAssertGreaterThan(try tallestRow(of: VaultTagsList(workspace: workspace, overview: overview)), try heightOfARowOfOneLine())
    }

    func testTheCalendarsQuestionWraps() throws {
        let actions = CalendarPanelActions(dailyNoteDays: { [] }, eventAccess: { _ in .notAsked }, events: { _ in [] }, openDailyNote: { _ in },
                                           openEventNote: { _ in }, opensDailyNotes: true)
        let model = CalendarPanelModel(today: CalendarDay(.now, in: .autoupdatingCurrent))
        let heights = try rowHeights(of: CalendarPanel(model: model, actions: actions, filesVersion: ""))

        // The question is the panel's last row. Its two lines of footnote text are little taller than a row's least height.
        XCTAssertGreaterThan(try XCTUnwrap(heights.last), try heightOfARowOfOneLine(), "\(heights)")
    }

    func testASearchsProblemWraps() throws {
        let problem = "The search has an opening parenthesis without its closing one, so nothing could be searched for."
        XCTAssertGreaterThan(try tallestRow(of: SidebarSearchEmptyRow(state: .problem(problem))), try heightOfARowOfOneLine() + Self.bodyLineHeight)
    }

    func testTheFileListsMessagesWrapWithoutAVaultAndInAnEmptyOne() async throws {
        let withoutVault = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        // Narrower than the other lists: "Open a vault to see its files here." fits one line of 320 points.
        XCTAssertGreaterThan(try tallestFileListRow(of: withoutVault, width: 200), try heightOfARowOfOneLine())

        let emptyVault = try TemporaryVault.make(prefix: "EmptySidebarExplanations", for: self).root
        let withEmptyVault = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await withEmptyVault.openFolderAsVault(emptyVault)
        try await waitUntil("the vault's root is listed") { withEmptyVault.listings.hasListedRoot }
        XCTAssertTrue(withEmptyVault.listings.rootEntries.isEmpty)
        XCTAssertGreaterThan(try tallestFileListRow(of: withEmptyVault, width: Self.sidebarWidth), try heightOfARowOfOneLine())
    }

    /// With the vault's folder deleted in the Finder, the list said "This vault is empty. Create a note…".
    func testAVaultWhoseFolderIsGoneIsNotCalledEmpty() async throws {
        let vault = try TemporaryVault.make(prefix: "GoneVaultExplanation", for: self).root
        let store = VaultStore(root: vault)
        let isGoneWhileThere = await EmptyVaultText.isFolderGone(of: store)
        XCTAssertFalse(isGoneWhileThere)

        try FileManager.default.removeItem(at: vault)
        let isGoneAfterwards = await EmptyVaultText.isFolderGone(of: store)
        XCTAssertTrue(isGoneAfterwards)
    }

    private static let bodyLineHeight = NSLayoutManager().defaultLineHeight(for: .preferredFont(forTextStyle: .body))

    private func heightOfARowOfOneLine() throws -> CGFloat {
        try tallestRow(of: Text("One line"))
    }

    private func rowHeights(of rows: some View) throws -> [CGFloat] {
        try rowHeights(ofList: List { rows }.listStyle(.sidebar), width: Self.sidebarWidth)
    }

    private func rowHeights(ofList list: some View, width: CGFloat) throws -> [CGFloat] {
        let defaults = try IsolatedDeviceState.make(prefix: "SidebarExplanationsMacTests", for: self).preferences
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = NSHostingView(rootView: list.defaultAppStorage(defaults))
        window.showInvisibly()
        window.contentView?.layoutSubtreeIfNeeded()
        let table = try XCTUnwrap(Self.firstTableView(in: window.contentView), "The rows are in the list's table.")
        return (0..<table.numberOfRows).map { row in table.rect(ofRow: row).height }
    }

    private func tallestFileListRow(of workspace: WorkspaceModel, width: CGFloat) throws -> CGFloat {
        let sidebar = VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        return try XCTUnwrap(rowHeights(ofList: NavigationStack { sidebar }, width: width).max())
    }

    private func tallestRow(of rows: some View) throws -> CGFloat {
        try XCTUnwrap(rowHeights(of: rows).max())
    }

    private static func firstTableView(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        if let tableView = view as? NSTableView { return tableView }
        for subview in view.subviews { if let found = firstTableView(in: subview) { return found } }
        return nil
    }
}
#endif
