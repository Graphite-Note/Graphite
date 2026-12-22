/**
 * File: FileListRevealHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Reveal in Sidebar brings a file far down the list on screen, its folders opened, on the iPad beside the
 *              documents and on an iPhone as the list comes back from the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// The whole window of a small vault of made-up notes, on an iPhone or an iPad simulator. Nothing here plays sound.
@MainActor
final class FileListRevealHostedTests: SettingsHostedTestCase {
    private let farNote = "Zoology/Birds/Swift.md"

    private func openVault() async throws -> WorkspaceModel {
        var files = [farNote: "# Swift\n", "First.md": "# First\n"]
        // Folders come first in the list, by name, so these stand above the far note's.
        for number in 100..<160 { files["Area \(number)/Note.md"] = "Text.\n" }
        for number in 100..<140 { files["Zoology/Animal \(number).md"] = "Text.\n" }
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "FileListReveal", files: files, for: self).root)
        return workspace
    }

    /// The file list, which scrolls; the note beside it has the file's name on screen too, outside any list.
    private var fileList: UICollectionView? {
        window.flatMap { window in
            scrollViews(in: window).compactMap { scrollView in scrollView as? UICollectionView }
                .first { list in list.contentSize.height > list.bounds.height }
        }
    }

    /// Whether the note's row is on screen, clear of the bars over the list's ends.
    private var isFarNoteOnScreen: Bool {
        guard let window, let fileList else { return false }
        let shownArea = window.bounds.insetBy(dx: 0, dy: 60)
        return accessibilityElements(in: fileList).contains { object in
            object.accessibilityLabel == "Swift" && shownArea.contains(CGPoint(x: object.accessibilityFrame.midX, y: object.accessibilityFrame.midY))
        }
    }

    func testRevealBringsARowFarDownTheListOnScreenWithItsFoldersOpened() async throws {
        let workspace = try await openVault()
        await workspace.open(try VaultPath(farNote))
        let controller = isPhone ? try host(GraphiteRootView(workspace: workspace))
            : try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 1180, height: 820), horizontalSizeClass: .regular)
        if isPhone {
            _ = try await element(in: controller, "Home in the note's bar") { object in object.accessibilityLabel == "Home" }
        } else {
            let sidebarButton = try await element(in: controller, "the sidebar's button") { object in
                ["Show Sidebar", "Hide Sidebar"].contains(object.accessibilityLabel ?? "")
            }
            if sidebarButton.accessibilityLabel == "Show Sidebar" { await follow(sidebarButton) }
        }
        workspace.expandedFolders = []

        workspace.revealCurrentFile()

        try await waitUntil("the note's row is on screen", timeoutSeconds: 10) { self.isFarNoteOnScreen }
        XCTAssertEqual(workspace.selection?.rawValue, farNote, "The note stays open.")
        // On an iPhone the list scrolls once more as its slide to the front ends.
        if isPhone { try await waitUntil("the slide to the list has ended", timeoutSeconds: 10) { workspace.fileTreeContents.listArrivalCount > 0 } }
        // The same file asked for again, after the list was scrolled away, scrolls again. The list's place says so: the
        // rows it has scrolled away keep the frames they had on screen.
        let list = try XCTUnwrap(fileList)
        let top = -list.adjustedContentInset.top, revealedPlace = list.contentOffset.y
        XCTAssertGreaterThan(revealedPlace, top + 200, "The list was scrolled to the row.")
        list.setContentOffset(CGPoint(x: 0, y: top), animated: false)
        XCTAssertLessThan(list.contentOffset.y, top + 1, "The list is at its top.")
        workspace.revealCurrentFile()
        try await waitUntil("the list is scrolled to the row again", timeoutSeconds: 10) { list.contentOffset.y > revealedPlace - 60 }
        XCTAssertTrue(isFarNoteOnScreen, "The note's row is on screen again.")
    }
}
#endif
