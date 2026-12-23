/**
 * File: FileListRevealHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Reveal in Sidebar brings a file far down the list on screen, its folders opened, on the iPad beside the
 *              documents and on an iPhone as the list comes back from the note, also when its row and the request come
 *              in one turn; and a folder opened as its row comes lists its contents.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
import Observation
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

    private func hostWindow(of workspace: WorkspaceModel) throws -> UIViewController {
        isPhone ? try host(GraphiteRootView(workspace: workspace))
            : try host(GraphiteRootView(workspace: workspace), size: CGSize(width: 1180, height: 820), horizontalSizeClass: .regular)
    }

    private func showSidebarIfHidden(in controller: UIViewController) async throws {
        let sidebarButton = try await element(in: controller, "the sidebar's button") { object in
            ["Show Sidebar", "Hide Sidebar"].contains(object.accessibilityLabel ?? "")
        }
        if sidebarButton.accessibilityLabel == "Show Sidebar" { await follow(sidebarButton) }
    }

    private func entry(_ path: String, isDirectory: Bool = false) throws -> VaultEntry {
        VaultEntry(path: try VaultPath(path), isDirectory: isDirectory, size: 0, modified: .distantPast)
    }

    private func rowCount(of list: UICollectionView) -> Int {
        (0..<list.numberOfSections).reduce(0) { count, section in count + list.numberOfItems(inSection: section) }
    }

    func testRevealBringsARowFarDownTheListOnScreenWithItsFoldersOpened() async throws {
        let workspace = try await openVault()
        await workspace.open(try VaultPath(farNote))
        let controller = try hostWindow(of: workspace)
        if isPhone {
            _ = try await element(in: controller, "Home in the note's bar") { object in object.accessibilityLabel == "Home" }
        } else {
            try await showSidebarIfHidden(in: controller)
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

    /// The order the test above met only now and then: the row is among the list's rows before the list has drawn it, when
    /// a scroll to it is dropped. Here the file is asked for and its folder's rows come in one turn of the main queue.
    func testAFileWhoseRowComesInTheTurnItIsAskedForIsScrolledTo() async throws {
        let contents = FileTreeContents()
        let zoology = try VaultPath("Zoology"), birds = try VaultPath("Zoology/Birds")
        let areas = try (100..<160).map { number in try entry("Area \(number)", isDirectory: true) }
        contents.apply(rootEntries: areas + [try entry("Zoology", isDirectory: true)], expandedFolders: [zoology, birds])
        contents.setChildren([try entry(farNote)], of: birds)
        let state = RevealingListState()
        _ = try host(RevealingList(contents: contents, state: state), size: CGSize(width: 320, height: 820))
        try await waitUntil("the list is laid out") { self.fileList?.numberOfItems(inSection: 0) == areas.count + 1 }
        let list = try XCTUnwrap(fileList)
        let top = list.contentOffset.y
        let animals = try (100..<140).map { number in try entry("Zoology/Animal \(number).md") }

        state.fileToReveal = try VaultPath(farNote)
        contents.setChildren([try entry("Zoology/Birds", isDirectory: true)] + animals, of: zoology)

        try await waitUntil("the file was brought on screen", timeoutSeconds: 10) { state.fileToReveal == nil }
        try await waitUntil("the note's row is on screen", timeoutSeconds: 10) { self.isFarNoteOnScreen }
        XCTAssertGreaterThan(list.contentOffset.y, top + 200, "The list was scrolled to the row.")
    }

    /// A folder's row drawn from inside the notice that it was opened read it as closed and never listed it.
    func testAFolderOpenedInTheTurnItsRowComesListsItsContents() async throws {
        let workspace = device.makeWorkspace()
        let files = ["Area/Inner/Deep.md": "Text.\n", "Area/Note.md": "Text.\n"]
        try await workspace.openFolderAsVault(try TemporaryVault.make(prefix: "FileListOpenedFolder", files: files, for: self).root)
        let controller = try hostWindow(of: workspace)
        if !isPhone { try await showSidebarIfHidden(in: controller) }
        let contents = workspace.fileTreeContents, area = try VaultPath("Area"), inner = try VaultPath("Area/Inner")
        workspace.expandedFolders = [area]
        _ = try await element(in: controller, "the row of the folder inside") { object in object.accessibilityLabel == "Inner" }
        let list = try XCTUnwrap(scrollViews(in: controller.view).compactMap { scrollView in scrollView as? UICollectionView }.first { list in
            accessibilityElements(in: list).contains { object in object.accessibilityLabel == "Inner" }
        })
        // Its row goes, as before another app made the folder.
        let rowCountBefore = rowCount(of: list)
        contents.setChildren([try entry("Area/Note.md")], of: area)
        try await waitUntil("the row of the folder inside is gone", timeoutSeconds: 10) { self.rowCount(of: list) == rowCountBefore - 1 }

        contents.setChildren([try entry("Area/Inner", isDirectory: true), try entry("Area/Note.md")], of: area)
        workspace.expandedFolders.insert(inner)

        let deepNote = try VaultPath("Area/Inner/Deep.md")
        try await waitUntil("the folder lists its contents", timeoutSeconds: 10) { contents.isShown(deepNote) }
    }
}

@MainActor @Observable
private final class RevealingListState {
    var fileToReveal: VaultPath?
}

/// The file list's reveal round a list of plain rows, whose folders are all listed.
private struct RevealingList: View {
    let contents: FileTreeContents
    @Bindable var state: RevealingListState

    var body: some View {
        ScrollViewReader { scrollProxy in
            List {
                ForEach(contents.shownRows) { row in Text(row.entry.path.stem) }
            }
            .listStyle(.sidebar)
            .modifier(FileListReveal(contents: contents, areFoldersOpen: { _ in true }, listFoldersAbove: { _ in true }, scrollProxy: scrollProxy,
                                     scrollsOnlyOffScreenRow: false, isListShown: true, slidesToFront: false, fileToReveal: $state.fileToReveal))
        }
    }
}
#endif
