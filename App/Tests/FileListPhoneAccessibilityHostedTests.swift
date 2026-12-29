/**
 * File: FileListPhoneAccessibilityHostedTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: What VoiceOver reads on an iPhone's file list: no decorative icon as an element of its own (the folder
 *              icon, the disclosure chevron and the vault menu's chevron were read "Move", "Forward" and "Go Down"),
 *              the lists reached from its bar, its search and its ••• menu named, with the way back to the files, folders
 *              with their name and whether they are open, and touch targets of 44 points.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 29/12/2026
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

    private static let bookmarks = #"{"items":[{"type":"file","ctime":1,"path":"Soup.md","title":"Dinner tonight"}]}"#

    private func openFileList(files: [String: String], width: CGFloat = 402) async throws -> (WorkspaceModel, UIViewController) {
        let vault = try TemporaryVault.make(prefix: "FileListPhoneAccessibility", files: files, for: self).root
        device.defaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: width, height: 874), horizontalSizeClass: .compact)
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

    func testTheFolderReadsItsNameWhetherItIsOpenAndAnActionToOpenIt() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (_, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n", "Soup.md": "# Soup\n"])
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

    // MARK: The lists beside the files

    /// The files have no row of tabs above them (2026-12-24), so a vault without bookmarks starts with its files; the other
    /// lists are the first items of the ••• menu.
    func testNoRowOfTabsIsAboveTheFilesAndTheBarHasTheGraphAndTheMenu() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (_, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n"])
        _ = try await element(in: controller, "the bar's Graph View button") { object in object.accessibilityLabel == "Graph View" }
        let tree = labels(in: controller)
        for name in ["Files", "Tags", "Properties", "Bookmarks", "Calendar"] {
            XCTAssertFalse(tree.contains(name), "\(name) is no tab: \(tree)")
        }
    }

    func testTheCalendarShowsInPlaceOfTheFilesAndBackReturnsToThem() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n"])
        workspace.showSidebarPanel(.calendar)
        _ = try await element(in: controller, "the calendar's month") { object in object.accessibilityLabel == "Previous Month" }
        XCTAssertNil(find(in: controller) { object in object.accessibilityLabel == "Settings" }, "The way back stands where Settings was.")

        await follow(try await element(in: controller, "the way back") { object in object.accessibilityLabel == "Back to Files" })
        _ = try await element(in: controller, "the files") { object in object.accessibilityLabel == "Recipes" }
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .files)
        _ = try await element(in: controller, "Settings in its place again") { object in object.accessibilityLabel == "Settings" }
    }

    /// What a navigation bar shows under this name, on the screen: a bar hidden by a search in front keeps its items.
    private func shownInBar(_ name: String) -> NSObject? {
        guard let window else { return nil }
        let isHidden: (UIView) -> Bool = { view in sequence(first: view, next: \.superview).contains { view in view.isHidden || view.alpha < 0.01 } }
        return navigationBars(in: window).filter { bar in !isHidden(bar) && window.bounds.intersects(bar.convert(bar.bounds, to: window)) }
            .flatMap { bar in accessibilityElements(in: bar) }
            .first { object in
                guard object.accessibilityLabel == name, object.accessibilityFrame.width > 1 else { return false }
                return (object as? UIView).map { view in !isHidden(view) } ?? true
            }
    }

    private func navigationBars(in view: UIView) -> [UINavigationBar] {
        ((view as? UINavigationBar).map { bar in [bar] } ?? []) + view.subviews.flatMap(navigationBars)
    }

    /// The bar's way back and title, both on the screen and beside each other. The title was missing, and Back a chevron alone.
    private func assertBar(titled title: String, backTo backTitle: String, file: StaticString = #filePath, line: UInt = #line) async throws {
        try await waitUntil("the bar is titled \(title)") { self.shownInBar(title) != nil }
        // A chevron alone is a circle of 44. Waited for: the button widens to its name while the bar changes.
        let showsBackName = { (self.shownInBar("Back to \(backTitle)")?.accessibilityFrame.width ?? 0) > 50 }
        try await waitUntil("the bar leads back to \(backTitle), by its name") { showsBackName() }
        if !showsBackName(), let shown = window?.rootViewController {
            attachWhatIsOnScreen(in: shown, named: "the way back to \(backTitle), beside \(title)")
        }
        let titleFrame = try XCTUnwrap(shownInBar(title), "No title \(title) in the bar.", file: file, line: line).accessibilityFrame
        let backFrame = try XCTUnwrap(shownInBar("Back to \(backTitle)"), "No way back in the bar.", file: file, line: line).accessibilityFrame
        XCTAssertLessThanOrEqual(backFrame.maxX, titleFrame.minX + 0.5, "The title stands clear of Back.", file: file, line: line)
    }

    func testAListsBarHasItsTitleAndTheNameOfTheWayBackAtEveryWidth() async throws {
        guard SettingsDevice.current == .phone else { return }
        for width: CGFloat in [320, 375, 402, 440] {
            let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n\n#breakfast\n"], width: width)
            workspace.showSidebarPanel(.tags)
            try await assertBar(titled: "Tags", backTo: "Files")
            attachWhatIsOnScreen(in: controller, named: "Tags at \(Int(width)) points")
            workspace.showSidebarPanel(.properties)
            try await assertBar(titled: "Properties", backTo: "Files")
        }
    }

    /// Chosen under the search field, a list came with the search still presented: no bar, so neither its title nor a way back.
    func testAListChosenInTheSearchEndsTheSearchAndHasItsBar() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "---\nmeal: morning\n---\n# Pancakes\n\n#breakfast\n"])
        func choose(_ list: String) async throws {
            workspace.searchFocusRequest += 1
            let row = try await element(in: controller, "\(list) under the search field") { object in
                object.accessibilityLabel == list && object.accessibilityHint == "Lists the vault's \(list.lowercased())"
            }
            await follow(row)
        }
        try await choose("Properties")
        try await assertBar(titled: "Properties", backTo: "Files")
        await follow(try await element(in: controller, "the property") { object in (object.accessibilityLabel ?? "").hasPrefix("meal") })
        try await assertBar(titled: "meal", backTo: "Properties")
        workspace.showFileTree()
        _ = try await element(in: controller, "the files") { object in object.accessibilityLabel == "Recipes" }
        // The list has its rows before the bar has changed. Nobody searches again before the files' own bar is back.
        _ = try await element(in: controller, "Settings in its place again") { object in object.accessibilityLabel == "Settings" }
        try await waitUntil("the way back has left the bar") { self.shownInBar("Back to Files") == nil }

        // A tag's notes are a search, which no field presented: the bar stays, and leads back to the tags.
        try await choose("Tags")
        try await assertBar(titled: "Tags", backTo: "Files")
        await follow(try await element(in: controller, "the tag") { object in (object.accessibilityLabel ?? "").contains("breakfast") })
        try await waitUntil("the tag's notes are searched") { workspace.sidebarSearch.query == "tag:#breakfast" }
        try await waitUntil("the bar leads back to the tags") { self.shownInBar("Back to Tags") != nil }
        await follow(try XCTUnwrap(shownInBar("Back to Tags")))
        try await assertBar(titled: "Tags", backTo: "Files")
        XCTAssertEqual(workspace.sidebarSearch.query, "")
    }

    /// On iPhone Duo's closed display the field stayed half off the screen with the keyboard, the list beside it narrower. In a
    /// window of the device's own size: the buttons beside the list are what made the difference.
    func testAListChosenTheMomentTheSearchOffersItClosesTheField() async throws {
        guard SettingsDevice.current == .phone else { return }
        for list in ["Properties", "Tags"] {
            let files = ["Recipes/Pancakes.md": "---\nmeal: morning\n---\n# Pancakes\n\n#breakfast\n"]
            let vault = try TemporaryVault.make(prefix: "ListChosenAtOnce", files: files, for: self).root
            device.defaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel)
            let workspace = device.makeWorkspace()
            try await workspace.openFolderAsVault(vault)
            let controller = try host(GraphiteRootView(workspace: workspace))
            _ = try await element(in: controller, "the files") { object in object.accessibilityLabel == "Recipes" }
            try await expectThroughout(seconds: 1.5)
            let insetsOfTheFiles = listInsets()
            workspace.searchFocusRequest += 1
            await follow(try await element(in: controller, "\(list) under the search field") { object in
                object.accessibilityLabel == list && object.accessibilityHint == "Lists the vault's \(list.lowercased())"
            })
            try await assertBar(titled: list, backTo: "Files")
            try await waitUntil("the field has let go of the keyboard") { !self.isSearchFieldInUse() }
            try await expectThroughout(seconds: 1.5, "the field stays closed after \(list)") { !isSearchFieldInUse() }
            XCTAssertEqual(listInsets(), insetsOfTheFiles, "\(list) has the room the files had.")
            attachWhatIsOnScreen(in: controller, named: "\(list) chosen at once")
        }
    }

    /// On iPhone Duo's closed display the system took the field away again, with the keyboard, in 13 of 14 tries.
    func testASearchAskedForAsTheListAppearsEndsUpOpen() async throws {
        guard SettingsDevice.current == .phone else { return }
        let vault = try TemporaryVault.make(prefix: "SearchAtOnce", files: ["Recipes/Pancakes.md": "# Pancakes\n"], for: self).root
        device.defaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        let controller = try host(GraphiteRootView(workspace: workspace))
        _ = try await element(in: controller, "the files") { object in object.accessibilityLabel == "Recipes" }
        workspace.searchFocusRequest += 1
        // Longer than the first try, the rest after it and the second one take together.
        try await expectThroughout(seconds: 3)
        XCTAssertTrue(isSearchFieldInUse(), "The search is open, with the keyboard.")
    }

    private func isSearchFieldInUse() -> Bool {
        window.map { window in views(of: UISearchTextField.self, in: window).contains(where: \.isFirstResponder) } ?? false
    }

    /// What the bars, the buttons and the search field at the sides take from the lists on the screen.
    private func listInsets() -> Set<CGFloat> {
        Set((window.map { window in views(of: UICollectionView.self, in: window) } ?? []).map { list in list.safeAreaInsets.right.rounded() })
    }

    private func views<Found: UIView>(of kind: Found.Type, in view: UIView) -> [Found] {
        ((view as? Found).map { found in [found] } ?? []) + view.subviews.flatMap { subview in views(of: kind, in: subview) }
    }

    private func pageSwipes(in view: UIView) -> [FileListPageBackSwipeView] {
        ((view as? FileListPageBackSwipeView).map { swipe in [swipe] } ?? []) + view.subviews.flatMap(pageSwipes)
    }

    func testTheEdgeSwipeGoesBackFromAListAndIsNotOverTheFiles() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n\n#breakfast\n"])
        XCTAssertTrue(pageSwipes(in: controller.view).isEmpty, "The files' rows keep every swipe.")
        workspace.showSidebarPanel(.tags)
        try await waitUntil("the swipe is over the tags") { self.pageSwipes(in: controller.view).count == 1 }
        let swipe = try XCTUnwrap(pageSwipes(in: controller.view).first)
        swipe.finish(translation: 60, velocity: -200, width: 402)
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .tags, "A finger going back to the edge stays.")
        swipe.finish(translation: 150, velocity: 900, width: 402)
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .files)
        try await waitUntil("the swipe has left with the tags") { self.pageSwipes(in: controller.view).isEmpty }
    }

    func testAPropertysValuesGoBackToThePropertiesAndTheseToTheFiles() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "---\nmeal: breakfast\n---\n# Pancakes\n"])
        workspace.showSidebarPanel(.properties)
        await follow(try await element(in: controller, "the property") { object in (object.accessibilityLabel ?? "").hasPrefix("meal") })
        _ = try await element(in: controller, "its value") { object in object.accessibilityLabel == "breakfast" }
        XCTAssertNil(find(in: controller) { object in object.accessibilityLabel == "Back to Files" }, "One way back, one level.")
        await follow(try await element(in: controller, "the way back to the properties") { object in object.accessibilityLabel == "Back to Properties" })
        _ = try await element(in: controller, "the way back to the files") { object in object.accessibilityLabel == "Back to Files" }
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .properties)
    }

    /// The list was labelled with the panel stored last, which was not in front.
    func testASearchAskedForByALinkLeadsBackToTheFiles() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n"])
        workspace.showSidebarPanel(.calendar)
        _ = try await element(in: controller, "the way back to the files") { object in object.accessibilityLabel == "Back to Files" }
        await workspace.handle(try XCTUnwrap(URL(string: "graphite://search?query=pancakes")))
        try await waitUntil("the files are under the search") { workspace.sidePanels.sidebarPanel == .files }
        XCTAssertEqual(workspace.sidebarSearch.query, "pancakes")
        XCTAssertNil(find(in: controller) { object in object.accessibilityLabel == "Back to Calendar" })
    }

    /// HUNT-155 on the iPhone: a search started from the tags hides them, and one tap ends the search and shows them again.
    func testASearchFromTheTagsLeadsBackToThemAndTheyLeadBackToTheFiles() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n\n#breakfast\n"])
        workspace.showSidebarPanel(.tags)
        _ = try await element(in: controller, "the way back to the files") { object in object.accessibilityLabel == "Back to Files" }

        workspace.sidebarSearch.query = "pancakes"
        await follow(try await element(in: controller, "the way back to the tags") { object in object.accessibilityLabel == "Back to Tags" })
        try await waitUntil("the search has ended") { workspace.sidebarSearch.query.isEmpty }
        XCTAssertEqual(workspace.sidePanels.sidebarPanel, .tags)
        _ = try await element(in: controller, "the way back to the files again") { object in object.accessibilityLabel == "Back to Files" }
    }

    /// Read from the heading: the list keeps the cells of folded rows, hidden, and their labels are still found in it.
    private func waitUntilBookmarks(are state: String, in controller: UIViewController) async throws {
        try await waitUntil("the bookmarks are \(state)") {
            self.find(in: controller) { object in object.accessibilityLabel == "Bookmarks" }?.accessibilityValue == state
        }
    }

    func testTheBookmarksFoldAboveTheFilesAndTheCommandForThemUnfoldsThem() async throws {
        guard SettingsDevice.current == .phone else { return }
        let (workspace, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n", "Soup.md": "# Soup\n",
                                                                     ".obsidian/bookmarks.json": Self.bookmarks])
        let heading = try await element(in: controller, "the bookmarks' heading") { object in object.accessibilityLabel == "Bookmarks" }
        XCTAssertEqual(heading.accessibilityValue, "Expanded", "Unfolded until it is folded.")
        let bookmark = try await element(in: controller, "the bookmark") { object in object.accessibilityLabel == "Dinner tonight" }
        let folder = try XCTUnwrap(find(in: controller) { object in object.accessibilityLabel == "Recipes" })
        XCTAssertLessThan(heading.accessibilityFrame.minY, bookmark.accessibilityFrame.minY)
        XCTAssertLessThan(bookmark.accessibilityFrame.minY, folder.accessibilityFrame.minY, "The bookmarks are above the files.")

        await follow(heading)
        try await waitUntilBookmarks(are: "Collapsed", in: controller)
        XCTAssertEqual(device.defaults.object(forKey: SidebarPanelSettingKey.showsBookmarksAboveFiles) as? Bool, false, "They stay folded at the next launch.")
        try await waitUntil("the first folder is right under the heading") {
            guard let heading = self.find(in: controller, matching: { object in object.accessibilityLabel == "Bookmarks" }),
                  let folder = self.find(in: controller, matching: { object in object.accessibilityLabel == "Recipes" }) else { return false }
            return abs(folder.accessibilityFrame.minY - heading.accessibilityFrame.maxY) < 1
        }

        for _ in 1...2 { // The command can ask again.
            workspace.showSidebarPanel(.bookmarks)
            try await waitUntilBookmarks(are: "Expanded", in: controller)
            _ = try await element(in: controller, "the bookmark, asked for") { object in object.accessibilityLabel == "Dinner tonight" }
            XCTAssertNotNil(find(in: controller) { object in object.accessibilityLabel == "Recipes" }, "The files stay under them.")
            XCTAssertEqual(device.defaults.object(forKey: SidebarPanelSettingKey.showsBookmarksAboveFiles) as? Bool, false, "Unfolded for now only.")
            await follow(try await element(in: controller, "the heading") { object in object.accessibilityLabel == "Bookmarks" })
            try await waitUntilBookmarks(are: "Collapsed", in: controller)
        }
    }

    func testFiveBookmarksShowUntilShowAllIsChosen() async throws {
        guard SettingsDevice.current == .phone else { return }
        let items = (1...7).map { number in #"{"type":"file","ctime":\#(number),"path":"Soup.md","title":"Bookmark \#(number)"}"# }
        let (_, controller) = try await openFileList(files: ["Recipes/Pancakes.md": "# Pancakes\n", "Soup.md": "# Soup\n",
                                                             ".obsidian/bookmarks.json": #"{"items":["# + items.joined(separator: ",") + "]}"])
        _ = try await element(in: controller, "the fifth bookmark") { object in object.accessibilityLabel == "Bookmark 5" }
        XCTAssertNil(find(in: controller) { object in object.accessibilityLabel == "Bookmark 6" })
        await follow(try await element(in: controller, "Show All") { object in object.accessibilityLabel == "Show All 7 Bookmarks" })
        _ = try await element(in: controller, "the last bookmark") { object in object.accessibilityLabel == "Bookmark 7" }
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
