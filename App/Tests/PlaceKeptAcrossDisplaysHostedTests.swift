/**
 * File: PlaceKeptAcrossDisplaysHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of what a phone's window shows after iPhone Duo opens or closes: the note, the file list or
 *              the library that was in front before, and the sidebar as it was; and that Home closes a note it left early.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 26/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Run on an iPhone simulator; the window is made as wide as iPhone Duo's displays and given their width classes. Nothing
/// here plays sound.
@MainActor
final class PlaceKeptAcrossDisplaysHostedTests: SettingsHostedTestCase {
    private static let closed = CGSize(width: 466, height: 678)
    private static let open = CGSize(width: 951, height: 669)

    private func makeWorkspace(showingFilesAs presentation: LibraryPresentation) async throws -> WorkspaceModel {
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = presentation
        let vault = try TemporaryVault.make(prefix: "PlaceKept", files: ["Filters.md": "# Filters\n", "Welcome.md": "# Welcome\n"], for: self)
        try await workspace.openFolderAsVault(vault.root)
        return workspace
    }

    private func change(_ controller: UIViewController, to size: CGSize, _ widthClass: UIUserInterfaceSizeClass) throws {
        controller.traitOverrides.horizontalSizeClass = widthClass
        try XCTUnwrap(window).frame = CGRect(origin: .zero, size: size)
        controller.view.layoutIfNeeded()
    }

    /// The note's own way to the file list, which the closed display has while a note is in front.
    private func homeButton(in controller: UIViewController) -> NSObject? {
        find(in: controller) { object in
            (object as? UIAccessibilityIdentification)?.accessibilityIdentifier == "phoneHomeButton" || object.accessibilityLabel == "Home"
        }
    }

    /// Whether a navigation stack below `controller` is on its way from one page to another.
    private func isSlidingToAnotherPage(_ controller: UIViewController) -> Bool {
        (controller as? UINavigationController)?.transitionCoordinator != nil || controller.children.contains(where: isSlidingToAnotherPage)
    }

    /// The house that leads the open display's tabs in Library mode, selected while the library is in front.
    private func libraryButton(in controller: UIViewController) -> NSObject? {
        find(in: controller) { object in object.accessibilityLabel == "Library" && object.accessibilityTraits.contains(.button) }
    }

    func testANoteOpenedOnTheOpenDisplayIsInFrontOnTheClosedOne() async throws {
        guard isPhone else { return }
        for presentation in [LibraryPresentation.list, .library] {
            let workspace = try await makeWorkspace(showingFilesAs: presentation)
            let controller = try host(GraphiteRootView(workspace: workspace), size: Self.closed, horizontalSizeClass: .compact)
            try await waitUntil("the file list in front with nothing open", timeoutSeconds: 10) { self.homeButton(in: controller) == nil }
            try change(controller, to: Self.open, .regular)
            await workspace.open(try VaultPath("Filters.md"))
            try change(controller, to: Self.closed, .compact)
            try await waitUntil("the note in front once closed, files shown as \(presentation)", timeoutSeconds: 10) {
                self.homeButton(in: controller) != nil
            }
        }
    }

    func testTheLibraryAndTheNoteStayInFrontAcrossTheDisplays() async throws {
        guard isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .library)
        await workspace.open(try VaultPath("Filters.md"))
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.closed, horizontalSizeClass: .compact)
        try await waitUntil("the note in front", timeoutSeconds: 10) { self.homeButton(in: controller) != nil }

        try change(controller, to: Self.open, .regular)
        try await waitUntil("the note in front of the library once open", timeoutSeconds: 10) {
            self.libraryButton(in: controller)?.accessibilityTraits.contains(.selected) == false
        }
        await follow(try XCTUnwrap(libraryButton(in: controller)))
        try await waitUntil("the library in front", timeoutSeconds: 10) {
            self.libraryButton(in: controller)?.accessibilityTraits.contains(.selected) == true
        }

        try change(controller, to: Self.closed, .compact)
        try await waitUntil("the library in front once closed", timeoutSeconds: 10) { self.homeButton(in: controller) == nil }
        XCTAssertEqual(workspace.selection?.rawValue, "Filters.md", "Closing the device closes no file.")

        try change(controller, to: Self.open, .regular)
        try await waitUntil("the library in front once open again", timeoutSeconds: 10) {
            self.libraryButton(in: controller)?.accessibilityTraits.contains(.selected) == true
        }
    }

    /// Home closes the note it leaves a moment later, once the list is in front. Closed while the device was opening, the note
    /// left "No file is open" over the library.
    func testTheLibraryIsInFrontWhenTheDeviceOpensRightAfterHome() async throws {
        guard isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .library)
        await workspace.open(try VaultPath("Filters.md"))
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.closed, horizontalSizeClass: .compact)
        try await waitUntil("the note in front", timeoutSeconds: 10) { self.homeButton(in: controller) != nil }
        // The Home button is there some frames before the note has come up, and Home tapped then slides nothing (HUNT-1195).
        _ = await FrameRecorder.record { frame in frame < 12 }

        await follow(try XCTUnwrap(homeButton(in: controller)))
        try await waitUntil("the note slides away to the list", timeoutSeconds: 10) { self.isSlidingToAnotherPage(controller) }
        // A window made wide in the very frame a slide begins is left empty by UIKit, as no device can open so soon.
        _ = await FrameRecorder.record { frame in frame < 3 }
        XCTAssertNotNil(workspace.selection, "The device opens before Home has closed the note.")
        try change(controller, to: Self.open, .regular)
        try await waitUntil("the library in front once open", timeoutSeconds: 10) {
            self.libraryButton(in: controller)?.accessibilityTraits.contains(.selected) == true
        }
        try await expectThroughout(seconds: 2, "the library stays in front") {
            self.libraryButton(in: controller)?.accessibilityTraits.contains(.selected) == true
        }
        XCTAssertEqual(workspace.selection?.rawValue, "Filters.md", "The note stays in its tab.")
    }

    /// HUNT-1195: Home closes the note it leaves once the list is in front. In Library mode, and with Home tapped before the
    /// note had come up, the note could stay open behind the list. Several windows, as it depends on the moment of the tap.
    func testHomeClosesTheNoteOnceTheListIsInFront() async throws {
        guard isPhone else { return }
        for presentation in [LibraryPresentation.library, .list] {
            for frames in [0, 0, 1, 3, 12, 60] {
                let window = "files shown as \(presentation), Home tapped \(frames) frames after its button came"
                let workspace = try await makeWorkspace(showingFilesAs: presentation)
                await workspace.open(try VaultPath("Filters.md"))
                let controller = try host(GraphiteRootView(workspace: workspace), size: Self.closed, horizontalSizeClass: .compact)
                try await waitUntil("the Home button", timeoutSeconds: 10) { self.homeButton(in: controller) != nil }
                if frames > 0 { _ = await FrameRecorder.record { frame in frame < frames } }
                await follow(try XCTUnwrap(homeButton(in: controller)))
                var closedWhileItSlid = false
                try await waitUntil("the note closed, \(window)", timeoutSeconds: 5) {
                    if workspace.selection == nil, self.isSlidingToAnotherPage(controller) { closedWhileItSlid = true }
                    return workspace.selection == nil
                }
                XCTAssertFalse(closedWhileItSlid, "The note is there until it has slid away, \(window).")
                try await waitUntil("the list in front, \(window)", timeoutSeconds: 5) { self.homeButton(in: controller) == nil }
            }
        }
    }

    // MARK: The sidebar

    private func splitViewController(in controller: UIViewController) -> UISplitViewController? {
        (controller as? UISplitViewController) ?? controller.children.lazy.compactMap { child in self.splitViewController(in: child) }.first
    }

    private func expectSidebar(_ isShown: Bool, in controller: UIViewController, _ situation: String) async throws {
        try await waitUntil("the sidebar is \(isShown ? "shown" : "away"), \(situation)", timeoutSeconds: 10) {
            self.splitViewController(in: controller).map { split in (split.displayMode != .secondaryOnly) == isShown } ?? false
        }
        try await expectThroughout(seconds: 1, "and stays so, \(situation)") {
            self.splitViewController(in: controller).map { split in (split.displayMode != .secondaryOnly) == isShown } ?? false
        }
    }

    /// Opened upright and turned: a sideways window on a simulator that stands upright opens without its sidebar.
    private func openedSideways(_ workspace: WorkspaceModel) async throws -> UIViewController {
        let upright = CGSize(width: Self.open.height, height: Self.open.width)
        let controller = try host(GraphiteRootView(workspace: workspace), size: upright, horizontalSizeClass: .regular)
        try await expectThroughout(seconds: 0.5)
        try change(controller, to: Self.open, .regular)
        try await expectSidebar(true, in: controller, "sideways")
        return controller
    }

    private func closeAndOpen(_ controller: UIViewController) async throws {
        try change(controller, to: Self.closed, .compact)
        try await expectThroughout(seconds: 0.5)
        try change(controller, to: Self.open, .regular)
    }

    /// The closed display stands upright, so opening the device read as a turn sideways and brought the sidebar back beside a
    /// note, or beside two, whose sidebar had been put away (seen in the iPhone Duo simulator, 2026-12-24).
    func testTheSidebarIsAsItWasWhenTheDeviceOpensAgain() async throws {
        guard isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .list)
        let controller = try await openedSideways(workspace)
        await workspace.open(try VaultPath("Filters.md"))
        try await expectSidebar(true, in: controller, "beside one note")
        try await closeAndOpen(controller)
        try await expectSidebar(true, in: controller, "opened again after it was shown")

        await follow(try await element(in: controller, "Hide Sidebar") { object in object.accessibilityLabel == "Hide Sidebar" })
        try await expectSidebar(false, in: controller, "put away by hand")
        try await closeAndOpen(controller)
        try await expectSidebar(false, in: controller, "opened again after it was put away")
    }

    func testTwoNotesKeepTheOpenDisplayToThemselvesWhenTheDeviceOpensAgain() async throws {
        guard isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .list)
        let controller = try await openedSideways(workspace)
        await workspace.open(try VaultPath("Filters.md"))
        try await expectSidebar(true, in: controller, "beside one note")
        let welcome = try VaultPath("Welcome.md")
        await workspace.open(welcome, placement: .otherGroup)
        try await expectSidebar(false, in: controller, "with two notes")
        try await closeAndOpen(controller)
        try await expectSidebar(false, in: controller, "with two notes, opened again")

        await workspace.closeTab(try XCTUnwrap(workspace.layout.tabID(showing: welcome)))
        try await expectSidebar(true, in: controller, "back once one note is left")
    }

    func testTheFileListInFrontIsThereWhenTheDeviceOpensAgain() async throws {
        guard isPhone else { return }
        let workspace = try await makeWorkspace(showingFilesAs: .list)
        let controller = try await openedSideways(workspace)
        await workspace.open(try VaultPath("Filters.md"))
        await follow(try await element(in: controller, "Hide Sidebar") { object in object.accessibilityLabel == "Hide Sidebar" })
        try await expectSidebar(false, in: controller, "put away by hand")
        try change(controller, to: Self.closed, .compact)
        await follow(try await element(in: controller, "Home") { object in object.accessibilityLabel == "Home" })
        try await waitUntil("the file list in front", timeoutSeconds: 10) { self.homeButton(in: controller) == nil }
        try change(controller, to: Self.open, .regular)
        try await expectSidebar(true, in: controller, "opened with the file list in front")
    }
}
#endif
