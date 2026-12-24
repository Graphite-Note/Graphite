/**
 * File: MacSidebarNavigatorBarTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The Mac sidebar's top: the panels are a navigator bar of plain icons, not a segmented control, its row is a
 *              Mac control's height, and the filter field under it starts and ends where the row does. The inspector's links are rows, not push buttons.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-12 in a vault's window: under the title bar the sidebar drew a segmented control centred in a row of its
/// own, with ••• floating beside it, lined up with neither the filter field under it nor the list.
@MainActor
final class MacSidebarNavigatorBarTests: XCTestCase {
    func testThePanelsAreANavigatorBarInLineWithTheFilterField() async throws {
        let vault = try TemporaryVault.make(prefix: "MacSidebarNavigatorBar", for: self).root
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Course"), withIntermediateDirectories: true)
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Course/Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Course/Note.md"), placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        window.setContentSize(NSSize(width: 1_200, height: 820))
        var sidebarView: NSView?
        var filterField: NSTextField?
        try await waitUntil("the sidebar shows its filter field") {
            window.layoutIfNeeded()
            sidebarView = Self.splitViewController(in: window)?.splitViewItems.first?.viewController.view
            filterField = sidebarView.flatMap(Self.filterField(in:))
            return filterField != nil
        }
        let sidebar = try XCTUnwrap(sidebarView)
        let field = try XCTUnwrap(filterField)
        XCTAssertTrue(Self.descendants(of: sidebar).allSatisfy { view in !(view is NSSegmentedControl) },
                      "The panels are plain icons, not a segmented control.")

        let fieldFrame = field.convert(field.bounds, to: sidebar)
        let titleBarBottom = sidebar.safeAreaInsets.top
        let fieldTop = sidebar.isFlipped ? fieldFrame.minY : sidebar.bounds.height - fieldFrame.maxY
        // The row of panels (28 pt) and the field's own inner padding (5 pt) above its text: the old row was a segmented
        // control's track with 6 pt above and below it.
        XCTAssertLessThanOrEqual(fieldTop - titleBarBottom, SidebarNavigatorBarLayout.rowHeight + 8,
                                 "The filter field is one Mac control's row under the title bar.")
        XCTAssertGreaterThanOrEqual(fieldTop - titleBarBottom, SidebarNavigatorBarLayout.rowHeight,
                                    "The row of panels stands between the title bar and the filter field.")
    }

    /// The inspector's seven panels as a segmented control ran past its edge at its usual width (2026-12-12).
    func testTheInspectorsPanelsAreTheSameRowOfIcons() async throws {
        let vault = try TemporaryVault.make(prefix: "MacInspectorNavigatorBar", for: self).root
        try Data("# Note\n\n## Part\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: NoteLinksInspector(session: session, workspace: workspace).environment(\.accent, .blue))
        window.contentView = content
        addTeardownBlock { @MainActor in window.contentView = nil; window.close() }
        // The Outline's list is drawn in the same pass as the row above it.
        try await waitUntil("the inspector shows the Outline's list") {
            window.layoutIfNeeded()
            return Self.descendants(of: content).contains { view in view is NSTableView }
        }
        XCTAssertTrue(Self.descendants(of: content).allSatisfy { view in !(view is NSSegmentedControl) },
                      "The inspector's panels are plain icons, not a segmented control wider than the inspector.")
    }

    /// Each outgoing link was a grey push button as wide as its words, its name cut after a line.
    func testAnOutgoingLinkIsARowAndNotAPushButton() async throws {
        let vault = try TemporaryVault.make(prefix: "MacInspectorOutgoingLinks", for: self).root
        try Data("[[Another note]]\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.sidePanels.inspectorPanel = .outgoingLinks
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        let content = NSHostingView(rootView: NoteLinksInspector(session: session, workspace: workspace).environment(\.accent, .blue))
        window.contentView = content
        addTeardownBlock { @MainActor in window.contentView = nil; window.close() }
        var picture: (dark: Int, paleGrey: Int) = (0, 0)
        try await waitUntil("the link is drawn below the row of panels and the section's title") {
            window.layoutIfNeeded()
            picture = try Self.pixelCounts(in: content, belowTop: 60)
            return picture.dark > 50
        }
        XCTAssertLessThan(picture.paleGrey, 600, "Only the letters' edges are grey; a push button's fill is thousands of pixels.")
    }

    /// How many pixels below the first `belowTop` points are as dark as letters, and how many are a button's pale grey.
    private static func pixelCounts(in view: NSView, belowTop: CGFloat) throws -> (dark: Int, paleGrey: Int) {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsHigh) / view.bounds.height
        var counts = (dark: 0, paleGrey: 0)
        for row in Int(belowTop * scale)..<bitmap.pixelsHigh {
            for column in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5 else { continue }
                if color.brightnessComponent < 0.4 { counts.dark += 1 }
                if (0.85...0.97).contains(color.brightnessComponent) { counts.paleGrey += 1 }
            }
        }
        return counts
    }

    private static func filterField(in view: NSView) -> NSTextField? {
        descendants(of: view).lazy.compactMap { view in view as? NSTextField }
            .first { field in field.isEditable && field.placeholderString == "Filter" && !field.isHiddenOrHasHiddenAncestor }
    }

    private static func descendants(of view: NSView) -> [NSView] {
        var found: [NSView] = []
        var views = [view]
        while let next = views.popLast() {
            found.append(next)
            views.append(contentsOf: next.subviews)
        }
        return found
    }

    private static func splitViewController(in window: NSWindow) -> NSSplitViewController? {
        var views = [window.contentView].compactMap { $0 }
        while let view = views.popLast() {
            if let splitView = view as? NSSplitView, let controller = splitView.delegate as? NSSplitViewController { return controller }
            views.append(contentsOf: view.subviews)
        }
        return nil
    }
}
#endif
