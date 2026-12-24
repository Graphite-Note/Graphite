/**
 * File: SidebarAndTitleBarHostedTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The iPad's sidebar and window bar in a real window (Docs/Sidebar-and-title-bar-todo.md): New in the
 *              sidebar's bar, Settings beside the vault's name and no List/Library switch in the sidebar, and the file's
 *              name at the same place at the start of the bar in Reading, Live Preview and Source, in landscape and portrait.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The whole window at an iPad's sizes, read through the accessibility tree. Needs an iPad simulator: a phone shows its
/// own list and bar, so the tests return at once there.
@MainActor
final class SidebarAndTitleBarHostedTests: SettingsHostedTestCase {
    private static let landscape = CGSize(width: 1194, height: 834)
    private static let portrait = CGSize(width: 834, height: 1194)

    private func openNote(_ name: String) async throws -> WorkspaceModel {
        let vault = try TemporaryVault.make(prefix: "SidebarAndTitleBar", files: ["\(name).md": "# \(name)\n\nText of \(name).\n"], for: self).root
        device.defaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("\(name).md"), placement: .currentTab)
        return workspace
    }

    /// Every view inside the window's navigation bars.
    private func navigationBarViews(in view: UIView) -> [UIView] {
        if view is UINavigationBar { return allViews(in: view) }
        return view.subviews.flatMap(navigationBarViews)
    }

    private func allViews(in view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(allViews)
    }

    private func attachScreenshot(named name: String) {
        guard let window else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Where the bar draws the file's name, in screen points: the left edge of the element named after the file inside a
    /// navigation bar (the tab, named "…, tab, …", is not in one).
    private func titleFrame(named fileName: String, in controller: UIViewController) async throws -> CGRect {
        var frame: CGRect?
        try await waitUntil("the bar's title \(fileName)", timeoutSeconds: 10) {
            let elements = self.navigationBarViews(in: controller.view).flatMap(self.accessibilityElements)
            frame = elements.first { object in
                let label = object.accessibilityLabel ?? ""
                return label.hasPrefix(fileName) && !label.contains(", tab, ") && object.accessibilityFrame.width > 0
            }?.accessibilityFrame
            return frame != nil
        }
        if frame == nil { attachWhatIsOnScreen(in: controller, named: "the bar's title") }
        return try XCTUnwrap(frame)
    }

    // MARK: Section 3: the file's name in one place

    func testTheFilesNameStaysAtTheStartOfTheBarInEveryView() async throws {
        guard !isPhone else { return }
        let workspace = try await openNote("Week 1")
        let session = try XCTUnwrap(workspace.markdownSession)
        for (size, situation) in [(Self.landscape, "in landscape"), (Self.portrait, "in portrait")] {
            let controller = try host(GraphiteRootView(workspace: workspace), size: size, horizontalSizeClass: .regular)
            var leftEdges: [NoteViewMode: CGFloat] = [:]
            for mode in [NoteViewMode.reading, .livePreview, .source] {
                session.viewMode = mode
                try await waitUntil("the note shows \(mode)") { session.viewMode == mode }
                // The bar lays out its items again on the main queue's next turns after the view's controls change.
                for _ in 0..<3 { await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } } }
                controller.view.layoutIfNeeded()
                let frame = try await titleFrame(named: "Week 1", in: controller)
                leftEdges[mode] = frame.minX
                attachScreenshot(named: "Title in \(mode) \(situation)")
            }
            let edges = leftEdges.values
            XCTAssertLessThanOrEqual((edges.max() ?? 0) - (edges.min() ?? 0), 1, "The name moves between views \(situation): \(leftEdges)")
            let reading = try XCTUnwrap(leftEdges[.reading])
            XCTAssertLessThan(reading, controller.view.bounds.midX, "The name is at the start of the bar \(situation), not centred.")
        }
    }

    // MARK: The sidebar put away and shown again

    private func splitViewController(in controller: UIViewController) -> UISplitViewController? {
        (controller as? UISplitViewController) ?? controller.children.lazy.compactMap(splitViewController(in:)).first
    }

    /// On the Mac a branch around the inspector kept a hidden sidebar from coming back (2026-12-24); the iPad has that
    /// branch (`NoteLinksInspectorColumn`).
    func testASidebarPutAwayComesBackAndStays() async throws {
        guard !isPhone else { return }
        let workspace = try await openNote("Week 1")
        let controller = try host(GraphiteRootView(workspace: workspace), size: Self.landscape, horizontalSizeClass: .regular)
        try await showSidebar(in: controller)
        let split = try XCTUnwrap(splitViewController(in: controller))
        for round in 1...2 {
            split.hide(.primary)
            try await waitUntil("the sidebar is put away, round \(round)", timeoutSeconds: 10) { split.displayMode == .secondaryOnly }
            split.show(.primary)
            try await waitUntil("the sidebar is back, round \(round)", timeoutSeconds: 10) { split.displayMode == .oneBesideSecondary }
            try await expectThroughout(seconds: 1, "the sidebar stays, round \(round)") { split.displayMode == .oneBesideSecondary }
        }
    }

    // MARK: Sections 1, 2 and 4: New one tap away in the sidebar's bar, Settings beside the vault, no List/Library switch

    func testTheSidebarShowsNewInItsBarSettingsBesideTheVaultAndNoListOrLibrarySwitch() async throws {
        guard !isPhone else { return }
        let workspace = try await openNote("Week 1")
        for (size, situation) in [(Self.landscape, "in landscape"), (Self.portrait, "in portrait")] {
            let controller = try host(GraphiteRootView(workspace: workspace), size: size, horizontalSizeClass: .regular)
            try await showSidebar(in: controller)
            try await waitUntil("the files are listed", timeoutSeconds: 15) {
                self.find(in: controller) { object in object.accessibilityLabel == "Week 1" } != nil
            }
            // Section 4 (2026-12-15): New, the graph and ••• share the sidebar's bar, which kept them out of a menu.
            let new = try await element(in: controller, "New in the sidebar's bar") { object in
                object.accessibilityLabel == "New" && object.accessibilityTraits.contains(.button)
            }
            let vaultName = try await element(in: controller, "the vault's name at the bottom of the sidebar") { object in
                object.accessibilityLabel?.hasPrefix("Vault ") == true
            }
            let settings = try await element(in: controller, "Settings beside the vault's name") { object in
                object.accessibilityLabel == "Settings" && object.accessibilityTraits.contains(.button)
            }
            XCTAssertEqual(settings.accessibilityFrame.midY, vaultName.accessibilityFrame.midY, accuracy: 12,
                           "Settings is on the vault's row at the bottom of the sidebar \(situation), not at its top.")
            XCTAssertLessThan(new.accessibilityFrame.midY, vaultName.accessibilityFrame.minY, "New is at the top of the sidebar \(situation).")
            XCTAssertTrue(window?.bounds.intersects(new.accessibilityFrame) ?? false, "New is on the screen \(situation).")
            XCTAssertGreaterThanOrEqual(new.accessibilityFrame.height, 28, "New is a button that can be hit \(situation).")
            // The switch's two segments were the buttons List and Library; the tab bar's house button is named Library too.
            let listSegment = find(in: controller) { object in object.accessibilityLabel == "List" && object.accessibilityTraits.contains(.button) }
            XCTAssertNil(listSegment, "No List/Library switch in the sidebar \(situation).")
            attachScreenshot(named: "Sidebar \(situation)")
        }
    }
}
#endif
