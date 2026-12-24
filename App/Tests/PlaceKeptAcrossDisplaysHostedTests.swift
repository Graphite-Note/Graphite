/**
 * File: PlaceKeptAcrossDisplaysHostedTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of what a phone's window shows after iPhone Duo opens or closes: the note, the file list or
 *              the library that was in front before.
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

        await follow(try XCTUnwrap(homeButton(in: controller)))
        try await waitUntil("the note slides away to the list", timeoutSeconds: 10) { self.isSlidingToAnotherPage(controller) }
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
}
#endif
