/**
 * File: LibraryModeSidebarHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Hosted tests of an iPad window in Library mode: the sidebar is folded away however the window opens and
 *              turns and is not seen on the way, and a window in List mode still shows its sidebar beside the documents
 *              sideways.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Found while taking pictures of the iPad app on 2026-12-22: a launch in Library mode, sideways, showed the sidebar
/// beside the library, with no button to hide it. Nothing here plays sound.
@MainActor
final class LibraryModeSidebarHostedTests: SettingsHostedTestCase {
    private static let sideways = CGSize(width: 1_194, height: 834)
    private static let upright = CGSize(width: 834, height: 1_194)

    private func makeWorkspace(showingFilesAs presentation: LibraryPresentation) async throws -> WorkspaceModel {
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = presentation
        let vault = try TemporaryVault.make(prefix: "LibraryModeSidebar", files: ["Lectures/Filters.md": "# Filters\n", "Welcome.md": "# Welcome\n"], for: self)
        try await workspace.openFolderAsVault(vault.root)
        return workspace
    }

    private func splitViewController(in controller: UIViewController) -> UISplitViewController? {
        if let splitViewController = controller as? UISplitViewController { return splitViewController }
        return controller.children.lazy.compactMap { child in self.splitViewController(in: child) }.first
    }

    private func turn(_ controller: UIViewController, to size: CGSize) throws {
        try XCTUnwrap(window).frame = CGRect(origin: .zero, size: size)
        controller.view.layoutIfNeeded()
    }

    /// Whether the window shows its sidebar, once the answer has stayed the same for 20 polls in a row.
    private func showsSidebar(in controller: UIViewController, _ situation: String) async throws -> Bool {
        var lastAnswer: Bool?
        var unchangedPolls = 0
        try await waitUntil("the sidebar has settled, \(situation)", timeoutSeconds: 15) {
            guard let splitViewController = self.splitViewController(in: controller) else { return false }
            let answer = splitViewController.displayMode != .secondaryOnly
            unchangedPolls = answer == lastAnswer ? unchangedPolls + 1 : 0
            lastAnswer = answer
            return unchangedPolls >= 20
        }
        if let window {
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            let attachment = XCTAttachment(image: picture)
            attachment.name = situation
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        return try XCTUnwrap(lastAnswer)
    }

    /// Without the rule for the first shape this fails on a simulator that stands sideways, and passes on one that stands
    /// upright; `SidebarAcrossTurnTests` holds the rule itself on every machine.
    func testALibraryWindowOpenedSidewaysHasNoSidebar() async throws {
        guard !isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .library)
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.sideways, horizontalSizeClass: .regular)
        let isShown = try await showsSidebar(in: controller, "Library opened sideways")
        XCTAssertFalse(isShown, "The library is the window's file browser: no sidebar beside it")
    }

    /// Every launch in Library mode showed the sidebar with its tags beside the library for a good part of a second, then
    /// slid it away (HUNT-1254).
    func testALibraryWindowShowsNoSidebarWhileItOpens() async throws {
        guard !isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .library)
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.sideways, horizontalSizeClass: .regular)
        var shownModes: [UISplitViewController.DisplayMode] = []
        try await waitUntil("the window has been watched while it opens", timeoutSeconds: 15, pollingIntervalSeconds: 0.005) {
            if let splitViewController = self.splitViewController(in: controller) { shownModes.append(splitViewController.displayMode) }
            return shownModes.count >= 120
        }
        XCTAssertEqual(shownModes.filter { mode in mode != .secondaryOnly }.count, 0, "of \(shownModes.count) looks saw the sidebar")
    }

    func testALibraryWindowOpenedUprightHasNoSidebarOnceSideways() async throws {
        guard !isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .library)
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.upright, horizontalSizeClass: .regular)
        let isShownUpright = try await showsSidebar(in: controller, "Library opened upright")
        XCTAssertFalse(isShownUpright)
        try turn(controller, to: Self.sideways)
        let isShownSideways = try await showsSidebar(in: controller, "Library turned sideways")
        XCTAssertFalse(isShownSideways, "A turn opens no sidebar beside the library")
    }

    func testAWindowSwitchedToLibraryUprightHasNoSidebarOnceSideways() async throws {
        guard !isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .list)
        // Opened upright and turned: a sideways window on a simulator that stands upright opens without List's sidebar too.
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.upright, horizontalSizeClass: .regular)
        _ = try await showsSidebar(in: controller, "List opened upright")
        try turn(controller, to: Self.sideways)
        let isShownInList = try await showsSidebar(in: controller, "List turned sideways")
        XCTAssertTrue(isShownInList, "List mode has its sidebar beside the documents sideways")
        try turn(controller, to: Self.upright)
        let isShownUpright = try await showsSidebar(in: controller, "List turned upright")
        XCTAssertFalse(isShownUpright)
        workspace.preferences.library.presentation = .library
        _ = try await showsSidebar(in: controller, "Switched to Library upright")
        try turn(controller, to: Self.sideways)
        let isShownInLibrary = try await showsSidebar(in: controller, "Switched to Library, turned sideways")
        XCTAssertFalse(isShownInLibrary, "The sidebar List mode had sideways does not come back beside the library")
    }

    /// Graph View from the sidebar over the documents opened under it, and so did the open note chosen again (HUNT-1256).
    func testTheGraphAndTheOpenNoteChosenAgainPutTheUprightSidebarAway() async throws {
        guard !isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .list)
        let welcome = try VaultPath("Welcome.md")
        await workspace.open(welcome)
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.upright, horizontalSizeClass: .regular)
        _ = try await showsSidebar(in: controller, "List opened upright on a note")

        try await showSidebar(in: controller)
        let isShownOverNote = try await showsSidebar(in: controller, "Sidebar over the note")
        XCTAssertTrue(isShownOverNote)
        await workspace.open(welcome)
        let isShownOverNoteChosenAgain = try await showsSidebar(in: controller, "The open note chosen again")
        XCTAssertFalse(isShownOverNoteChosenAgain, "The note chosen is in front, not under the sidebar")

        try await showSidebar(in: controller)
        let isShownBeforeGraph = try await showsSidebar(in: controller, "Sidebar before the graph")
        XCTAssertTrue(isShownBeforeGraph)
        workspace.showGraph()
        let isShownOverGraph = try await showsSidebar(in: controller, "Graph opened")
        XCTAssertFalse(isShownOverGraph, "The graph is in front, not under the sidebar")
    }

    func testAListWindowOpenedUprightShowsItsSidebarOnceSideways() async throws {
        guard !isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .list)
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.upright, horizontalSizeClass: .regular)
        let isShownUpright = try await showsSidebar(in: controller, "List opened upright")
        XCTAssertFalse(isShownUpright)
        try turn(controller, to: Self.sideways)
        let isShownSideways = try await showsSidebar(in: controller, "List opened upright, turned sideways")
        XCTAssertTrue(isShownSideways)
    }

    /// An iPad's window made wide, or iPhone Duo started closed and then opened: the system writes that every column shows
    /// while the window is narrow, and once more when it is wide (seen on iPhone Duo, 2026-12-24).
    func testALibraryWindowOpenedNarrowHasNoSidebarOnceWide() async throws {
        let workspace = try await makeWorkspace(showingFilesAs: .library)
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 400, height: 834), horizontalSizeClass: .compact)
        _ = try await showsSidebar(in: controller, "Library opened narrow")
        controller.traitOverrides.horizontalSizeClass = .regular
        try turn(controller, to: Self.sideways)
        let isShown = try await showsSidebar(in: controller, "Library opened narrow, made wide")
        XCTAssertFalse(isShown, "A window made wide opens no sidebar beside the library")
    }
}
#endif
