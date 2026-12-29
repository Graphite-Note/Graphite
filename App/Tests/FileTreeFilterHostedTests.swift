/**
 * File: FileTreeFilterHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The Files panel's filter and the search's folder: in the iPad's window: typing part of a folder's name
 *              in the filter shows that folder, choosing it keeps it open, the clear button brings the tree's expanded
 *              folders back, the sidebar's search is unaffected, a folder result reveals its folder, a keystroke's
 *              filtering of 30,000 files fits in a frame, and the list makes only the rows near the screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The whole window on the iPad simulator, found by what an assistive technology reads. Nothing here plays sound.
@MainActor
final class FileTreeFilterHostedTests: SettingsHostedTestCase {
    private func openWorkspace() async throws -> WorkspaceModel {
        let files = ["Batikha-hour/Steak.md": "We grilled steak.\n", "Courses/Week 1.md": "Steak is not on the syllabus.\n",
                     "Deep/Inner/Batikha notes.md": "Notes.\n", "Root.md": "Root.\n"]
        let vault = try TemporaryVault.make(prefix: "FileTreeFilterHosted", files: files, for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed") { workspace.hasCompletedIndexScan }
        workspace.expandedFolders = [try VaultPath("Courses")]
        return workspace
    }

    /// The window with its sidebar shown: a window with no file open starts with the sidebar hidden.
    private func showWindow(of workspace: WorkspaceModel) async throws -> UIViewController {
        let controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 1180, height: 820), horizontalSizeClass: .regular)
        try await showSidebar(in: controller)
        return controller
    }

    /// A file's row is named by its file name, which shows `.md` where Settings shows extensions.
    private func isNamed(_ object: NSObject, _ name: String) -> Bool {
        object.accessibilityLabel == name || object.accessibilityLabel == name + ".md"
    }

    private func shownRows(of workspace: WorkspaceModel) -> [String] {
        workspace.fileTreeContents.shownRows.map(\.entry.path.rawValue)
    }

    /// The sidebar's column has a compact width on the iPad too, where the field says "Filter by Name", as on the phone.
    private func filterField(in controller: UIViewController) -> UITextField? {
        textFields(in: controller.view).first { field in ["Filter", "Filter by Name"].contains(field.placeholder ?? "") && field.window != nil }
    }

    private func attachScreenshot(named name: String) {
        guard let window else { return }
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTypingPartOfAFolderNameShowsThatFolderAndClearingBringsTheTreeBack() async throws {
        guard SettingsDevice.current == .pad else { return } // The iPad's sidebar, whose field stays in its bar.
        let workspace = try await openWorkspace()
        let controller = try await showWindow(of: workspace)
        _ = try await element(in: controller, "the tree with Courses expanded") { object in self.isNamed(object, "Week 1") }

        var field: UITextField?
        try await waitUntil("the Files panel's filter field") {
            field = self.filterField(in: controller)
            return field != nil
        }
        let filterField = try XCTUnwrap(field)
        XCTAssertTrue(filterField.becomeFirstResponder())
        filterField.insertText("bati")
        let batikha = try await element(in: controller, "the matching folder, collapsed") { object in
            object.accessibilityLabel == "Batikha-hour" && object.accessibilityValue == "Collapsed"
        }
        // The list's own rows: its accessibility elements include the cells it keeps for reuse.
        try await waitUntil("only the matches and the folders above them show") {
            self.shownRows(of: workspace) == ["Batikha-hour", "Deep", "Deep/Inner", "Deep/Inner/Batikha notes.md"]
        }
        attachScreenshot(named: "Filtered by bati")

        // Choosing the matching folder opens it with all it holds, and keeps it open once the filter is cleared.
        try SynthesizedInputCapability.requireItReachesSystemControls(
            "A real tap on a folder while filtering opens it (checked on an iOS 26.5 simulator by XCUITest, 2026-11-27).")
        await follow(batikha)
        try await waitUntil("the chosen folder shows all it holds") { self.shownRows(of: workspace).prefix(2) == ["Batikha-hour", "Batikha-hour/Steak.md"] }
        XCTAssertEqual(workspace.expandedFolders, [try VaultPath("Courses")], "The tree's own expanded folders wait as they were")

        let clearButton = try await element(in: controller, "the clear button") { object in
            object.accessibilityLabel == "Clear Filter" && object.accessibilityTraits.contains(.button)
        }
        XCTAssertEqual(clearButton.accessibilityHint, "Clear Filter", "Its tooltip (`help`) says what it does")
        await follow(clearButton)
        try await waitUntil("the field is empty") { workspace.fileTreeContents.filter.text.isEmpty }
        try await waitUntil("the tree as it was, with the folder chosen while filtering still open") {
            self.shownRows(of: workspace) == ["Batikha-hour", "Batikha-hour/Steak.md", "Courses", "Courses/Week 1.md", "Deep", "Root.md"]
        }
        XCTAssertEqual(workspace.expandedFolders, [try VaultPath("Courses"), try VaultPath("Batikha-hour")])
        attachScreenshot(named: "Filter cleared")
    }

    /// The list makes the rows near the screen, not every row the filter keeps: a choice of view around each row made all of
    /// them, and a letter over 30,000 files held the screen for more than a second (2026-12-23).
    func testAFilterThatKeepsThousandsOfFilesMakesOnlyTheRowsNearTheScreen() async throws {
        var files: [String: String] = [:]
        for number in 0..<3_000 { files["Course \(number / 100)/Lecture \(number).md"] = "" }
        let vault = try TemporaryVault.make(prefix: "FileTreeFilterThousands", files: files, for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 60) { workspace.hasCompletedIndexScan }
        let controller: UIViewController
        if SettingsDevice.current == .phone {
            controller = try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 402, height: 874), horizontalSizeClass: .compact)
        } else {
            controller = try await showWindow(of: workspace)
        }
        _ = try await element(in: controller, "the tree") { object in object.accessibilityLabel == "Course 0" }

        let contents = workspace.fileTreeContents
        for text in ["l", "le", "lecture 1", "l", ""] {
            let rowsMadeBefore = contents.listRowsMadeCount
            contents.filter.text = text
            try await waitUntil("the list shows the rows for \"\(text)\"") {
                guard !text.isEmpty else { return !contents.filter.isFiltering }
                return contents.filter.result != nil && contents.shownRows.count > 1_000
            }
            let firstRow = text.isEmpty ? "Course 1" : text == "lecture 1" ? "Lecture 1" : "Lecture 0"
            _ = try await element(in: controller, "\(firstRow) for \"\(text)\"") { object in self.isNamed(object, firstRow) }
            XCTAssertLessThan(contents.listRowsMadeCount - rowsMadeBefore, 300, "Rows made for \"\(text)\", of \(contents.shownRows.count) shown")
        }
    }

    func testTheSidebarsSearchIsUnaffectedAndAFolderResultRevealsItsFolder() async throws {
        let workspace = try await openWorkspace()
        let controller = try await showWindow(of: workspace)
        _ = try await element(in: controller, "the tree") { object in self.isNamed(object, "Week 1") }
        workspace.fileTreeContents.filter.text = "root"
        try await waitUntil("the filtered tree") { self.shownRows(of: workspace) == ["Root.md"] }

        // The sidebar's search runs as before: full-text results, no folder without folder:, and no filter field.
        workspace.sidebarSearch.query = "steak"
        try await waitUntil("full-text results") { Set(workspace.sidebarSearch.results.map(\.path.rawValue)) == ["Batikha-hour/Steak.md", "Courses/Week 1.md"] }
        XCTAssertTrue(workspace.sidebarSearch.results.allSatisfy { result in result.kind == .file })
        try await waitUntil("the filter field gives way to the results") { self.filterField(in: controller) == nil }

        workspace.sidebarSearch.query = "folder:bati"
        let folderResult = try await element(in: controller, "the folder result, above the notes") { object in
            object.accessibilityLabel == "Batikha-hour" && object.accessibilityHint == "Folder. Reveals it in the file tree"
        }
        attachScreenshot(named: "folder:bati results")
        await follow(folderResult)
        try await waitUntil("the search is cleared") { workspace.sidebarSearch.query.isEmpty }
        XCTAssertTrue(workspace.fileTreeContents.filter.text.isEmpty, "Revealing a folder shows the whole tree")
        try await waitUntil("the folder revealed, expanded") { self.shownRows(of: workspace).prefix(2) == ["Batikha-hour", "Batikha-hour/Steak.md"] }
        attachScreenshot(named: "Folder revealed")
        XCTAssertEqual(workspace.fileTreeContents.revealedFolder?.rawValue, "Batikha-hour", "Marked as the selected row is")
    }

    /// One keystroke's work on the iPad: matching 30,000 file names in 300 folders and laying out the rows shown, within
    /// a frame (16 ms). The names are read and put in order once, off the main thread, before the first letter. The main
    /// thread's own processor time is judged, the least of five rounds: on a Mac busy with builds the clock also counted the
    /// time the thread waited for a processor, and the limit was missed with nothing in the filter changed (2026-12-24).
    /// A frame is what the app people use has, a Release build: 2 to 3 ms there. The same letters take a Debug build 12 to
    /// 18 ms, its code not optimized, so it gets three frames, which still fail a filter that became several times slower.
    func testFilteringThirtyThousandFilesFitsInAFrame() async throws {
        try TimingBudgets.requireTheOwnersDevice()
        let entries = try (0..<30_000).map { fileIndex in
            VaultEntry(path: try VaultPath(String(format: "Course %03d/Lecture %05d.md", fileIndex % 300, fileIndex)), isDirectory: false, size: 1, modified: .now)
        }
        let nameIndex = await Task.detached { FileTreeNameIndex(entries: entries, sortOrder: .alphabetical) }.value
        let filter = FileTreeFilter()
        filter.setNameIndex(nameIndex)
        let texts = ["l", "le", "lec", "lecture 1", "lecture 12", "lecture 123", "course 07", "nothing here"]
        var rowCounts: [String: Int] = [:], leastMilliseconds: [String: Double] = [:]
        for _ in 1...5 {
            for text in texts {
                let start = ProcessResourceUsage.mainThreadProcessorSeconds()
                filter.text = text
                let rowCount = filter.rows.count
                let milliseconds = (ProcessResourceUsage.mainThreadProcessorSeconds() - start) * 1_000
                rowCounts[text] = rowCount
                leastMilliseconds[text] = min(leastMilliseconds[text] ?? .infinity, milliseconds)
            }
        }
        let report = texts.map { text in String(format: "%@: %d rows in %.1f ms", text, rowCounts[text] ?? 0, leastMilliseconds[text] ?? 0) }
        print("FileTreeFilterHostedTests timing: " + report.joined(separator: "; "))
        let limitMilliseconds: Double = _isDebugAssertConfiguration() ? 48 : 16
        XCTAssertLessThan(leastMilliseconds.values.max() ?? .infinity, limitMilliseconds, report.joined(separator: "; "))
    }
}
#endif
