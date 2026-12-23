/**
 * File: FileListPhoneAccessibilityHostedTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: What VoiceOver reads on an iPhone's file list: no decorative icon as an element of its own (the folder
 *              icon, the disclosure chevron and the vault menu's chevron were read "Move", "Forward" and "Go Down"),
 *              every tab named, folders with their name and whether they are open, and touch targets of 44 points.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The whole window at an iPhone's width, read through the accessibility tree as VoiceOver reads it. Checks on an iPhone
/// simulator: the file list takes its phone form only on a phone, and the iPad has nothing of it to check. Nothing plays sound.
@MainActor
final class FileListPhoneAccessibilityHostedTests: SettingsHostedTestCase {
    /// The names SF Symbols read when nothing else names them: what the review heard where the list drew a folder icon, a
    /// disclosure chevron and the vault menu's chevron.
    private let symbolDefaultNames: Set<String> = ["Move", "Forward", "Go Down", "Folder", "Back", "Next", "Right"]

    private func openFileList(files: [String: String]) async throws -> (WorkspaceModel, UIViewController) {
        let vault = try TemporaryVault.make(prefix: "FileListPhoneAccessibility", files: files, for: self).root
        device.defaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 402, height: 874), horizontalSizeClass: .compact)
        try await waitUntil("the folder's row is listed", timeoutSeconds: 15) {
            self.find(in: controller) { object in object.accessibilityLabel == "Recipes" } != nil
        }
        return (workspace, controller)
    }

    private func labels(in controller: UIViewController) -> [String] {
        accessibilityElements(in: controller.view).compactMap(\.accessibilityLabel)
    }

    /// The labels of every node SwiftUI builds, those that are no element of their own among them: an assistive technology
    /// that lists a button's contents (an accessibility inspector, a UI test's snapshot) shows them.
    private func labelsOfEveryNode(in object: NSObject, depth: Int = 0) -> [String] {
        guard depth < 40 else { return [] }
        var found = [object.accessibilityLabel].compactMap { $0 }
        if let children = object.accessibilityElements {
            found += children.compactMap { child in child as? NSObject }.flatMap { labelsOfEveryNode(in: $0, depth: depth + 1) }
        } else if object.accessibilityElementCount() != NSNotFound, object.accessibilityElementCount() > 0 {
            found += (0..<object.accessibilityElementCount()).compactMap { index in object.accessibilityElement(at: index) as? NSObject }
                .flatMap { labelsOfEveryNode(in: $0, depth: depth + 1) }
        } else if let view = object as? UIView {
            found += view.subviews.flatMap { labelsOfEveryNode(in: $0, depth: depth + 1) }
        }
        return found
    }

    func testNoDecorativeIconIsInTheTreeEvenAsAPartOfAnotherNode() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (_, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n", "Soup.md": "# Soup\n"])
        let tree = labelsOfEveryNode(in: controller.view)
        for name in symbolDefaultNames {
            XCTAssertFalse(tree.contains(name), "No node is labelled \"\(name)\": \(tree)")
        }
    }

    func testNoDecorativeIconIsReadAsAnElementOfItsOwn() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (_, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n", "Soup.md": "# Soup\n"])
        let tree = labels(in: controller)
        for name in symbolDefaultNames {
            XCTAssertFalse(tree.contains(name), "No element is read \"\(name)\": \(tree)")
        }
    }

    func testEveryTabIsNamedAndTheFolderReadsItsNameWhetherItIsOpenAndAnActionToOpenIt() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (_, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n", "Soup.md": "# Soup\n"])
        let tree = labels(in: controller)
        for name in ["Files", "Tags", "Properties", "Bookmarks", "Calendar"] {
            XCTAssertTrue(tree.contains(name), "The \(name) tab is named, chosen or not: \(tree)")
        }
        let folder = try XCTUnwrap(find(in: controller) { object in object.accessibilityLabel == "Recipes" })
        XCTAssertEqual(folder.accessibilityValue, "Collapsed")
        XCTAssertTrue(folder.accessibilityTraits.contains(.button))
        let actionNames = (folder.accessibilityCustomActions ?? []).map(\.name)
        XCTAssertTrue(actionNames.contains("Expand"), "The folder offers Expand: \(actionNames)")

        await follow(folder)
        try await waitUntil("the folder opens and lists its note", timeoutSeconds: 15) {
            self.find(in: controller) { object in object.accessibilityLabel == "Pancakes" } != nil
        }
        let openFolder = try XCTUnwrap(find(in: controller) { object in object.accessibilityLabel == "Recipes" })
        XCTAssertEqual(openFolder.accessibilityValue, "Expanded")
        XCTAssertTrue((openFolder.accessibilityCustomActions ?? []).map(\.name).contains("Collapse"))
    }

    /// HUNT-155 on the iPhone: while a search shows its results, no tab above them is chosen; a tap on a tab ends the search
    /// and chooses that tab.
    func testNoTabIsChosenWhileSearchingAndATapOnOneEndsTheSearch() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n"])
        let tabNames = ["Files", "Tags", "Properties", "Bookmarks", "Calendar"]
        func chosenTabs() -> [String] {
            accessibilityElements(in: controller.view)
                .filter { object in tabNames.contains(object.accessibilityLabel ?? "") && object.accessibilityTraits.contains(.selected) }
                .compactMap(\.accessibilityLabel)
        }
        try await waitUntil("the Files tab is chosen before searching") { chosenTabs() == ["Files"] }

        workspace.searchQuery = "pancakes"
        try await waitUntil("no tab is chosen while the results show") { chosenTabs().isEmpty }

        await follow(try await element(in: controller, "the Tags tab") { object in object.accessibilityLabel == "Tags" })
        try await waitUntil("the tab tapped ends the search") { workspace.searchQuery.isEmpty }
        try await waitUntil("that tab is chosen") { chosenTabs() == ["Tags"] }
    }

    func testTheVaultTitleIsOneButtonNamedAfterTheVault() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n"])
        let title = try await element(in: controller, "the vault title") { object in (object.accessibilityLabel ?? "").hasPrefix("Vault, ") }
        XCTAssertEqual(title.accessibilityLabel, "Vault, \(workspace.title)")
    }

    func testTheCalendarsMonthButtonsAndDayRowsAreAtLeast44PointsEachWay() async throws {
        guard SettingsDevice.current == .phone else { return }
        let vault = try TemporaryVault.make(prefix: "FileListPhoneCalendar", files: ["Daily/2026-12-01.md": "# One\n"], for: self).root
        device.defaults.set(SidebarPanel.calendar.rawValue, forKey: SidebarPanelSettingKey.panel)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 402, height: 874), horizontalSizeClass: .compact)
        for name in ["Previous Month", "Next Month", "Today"] {
            let button = try await element(in: controller, name) { object in object.accessibilityLabel == name }
            XCTAssertGreaterThanOrEqual(button.accessibilityFrame.width, 43.9, "\(name) is 44 points wide: \(button.accessibilityFrame)")
            XCTAssertGreaterThanOrEqual(button.accessibilityFrame.height, 43.9, "\(name) is 44 points tall: \(button.accessibilityFrame)")
        }
        let previous = try XCTUnwrap(find(in: controller) { object in object.accessibilityLabel == "Previous Month" })
        let next = try XCTUnwrap(find(in: controller) { object in object.accessibilityLabel == "Next Month" })
        XCTAssertGreaterThanOrEqual(next.accessibilityFrame.minX, previous.accessibilityFrame.maxX - 0.5, "The two arrows do not overlap.")
        let days = accessibilityElements(in: controller.view).filter { object in (object.accessibilityLabel ?? "").contains(", daily note") || (object.accessibilityLabel ?? "").hasPrefix("Today") }
        XCTAssertFalse(days.isEmpty)
        for day in days { XCTAssertGreaterThanOrEqual(day.accessibilityFrame.height, 43.9, "\(day.accessibilityLabel ?? ""): \(day.accessibilityFrame)") }
    }

    func testTheSortOrderButtonIsAtLeast44PointsEachWay() async throws {
        let controller = try host(FileSortMenuButton(sortOrder: .constant(.alphabetical)), size: CGSize(width: 402, height: 200), horizontalSizeClass: .compact)
        let button = try await element(in: controller, "Sort Order") { object in object.accessibilityLabel == "Sort Order" }
        XCTAssertGreaterThanOrEqual(button.accessibilityFrame.width, 43.9, "\(button.accessibilityFrame)")
        XCTAssertGreaterThanOrEqual(button.accessibilityFrame.height, 43.9, "\(button.accessibilityFrame)")
    }
}
#endif
