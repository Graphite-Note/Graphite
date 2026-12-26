/**
 * File: LibraryScrollPlaceMacTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The library's grid on the Mac comes back at the row it was scrolled to, after a file that took its place, and
 *              starts at its top where it was left there.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class LibraryScrollPlaceMacTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let library = LibraryModel()
    private var window: NSWindow?

    override func setUp() async throws { _ = NSApplication.shared }

    override func tearDown() async throws {
        window?.close()
        window = nil
        testBed.tearDown()
    }

    private func libraryView(of workspace: WorkspaceModel) -> AnyView {
        AnyView(LibraryView(library: library, vault: workspace.libraryVault,
                            actions: workspace.libraryActions(openFile: { _ in }, requestCreation: { _, _ in }),
                            entries: workspace.libraryEntryPresentation { _, _ in }))
    }

    /// The library in a window of its own, which keeps its size: it grew to the height of the whole grid otherwise, and nothing
    /// was left to scroll.
    private func shownLibrary(of workspace: WorkspaceModel) -> NSHostingView<AnyView> {
        let hosting = NSHostingView(rootView: libraryView(of: workspace))
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        hosting.sizingOptions = []
        window.contentView = hosting
        window.showInvisibly()
        self.window = window
        return hosting
    }

    private func scroll(_ grid: NSScrollView, to height: CGFloat) {
        grid.contentView.scroll(to: CGPoint(x: 0, y: height))
        grid.reflectScrolledClipView(grid.contentView)
    }

    /// The grid that took the place of `formerGrid`, which stays in the window for a moment beside it.
    private func grid(after formerGrid: NSScrollView, in hosting: NSView) async throws -> NSScrollView {
        try await waitUntil("another grid is shown") {
            hosting.layoutSubtreeIfNeeded()
            let shown = self.scrollViews(in: hosting)
            return !shown.isEmpty && !shown.contains(formerGrid)
        }
        return try await grid(in: hosting)
    }

    private func scrollViews(in view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { scrollView in [scrollView] } ?? view.subviews.flatMap(scrollViews)
    }

    private func grid(in hosting: NSView) async throws -> NSScrollView {
        var grid: NSScrollView?
        try await waitUntil("the library's grid is laid out") {
            hosting.layoutSubtreeIfNeeded()
            grid = self.scrollViews(in: hosting).first { scrollView in (scrollView.documentView?.frame.height ?? 0) > scrollView.bounds.height }
            return grid != nil
        }
        return try XCTUnwrap(grid)
    }

    func testTheLibraryComesBackAtItsRowAfterAFile() async throws {
        let names = (1...200).map { number in String(format: "Note %03d.md", number) }
        let (workspace, _) = try await testBed.openedWorkspace(files: Dictionary(uniqueKeysWithValues: names.map { name in (name, "Text.") }))
        let hosting = shownLibrary(of: workspace)

        let gridLeft = try await grid(in: hosting)
        scroll(gridLeft, to: 2_000)
        try await waitUntil("the row at the top is known") { self.library.scrollPlaces.place(in: .root) != nil }
        hosting.layoutSubtreeIfNeeded()

        hosting.rootView = AnyView(Text("A file"))
        try await waitUntil("the file is shown") { hosting.layoutSubtreeIfNeeded(); return self.scrollViews(in: hosting).isEmpty }
        hosting.rootView = libraryView(of: workspace)
        let shownGrid = try await grid(in: hosting)
        try await waitUntil("the grid is at the row it was left at") { abs(shownGrid.contentView.bounds.minY - 2_000) < 260 }
        try await expectThroughout(seconds: 0.5, "the grid stays there") { abs(shownGrid.contentView.bounds.minY - 2_000) < 260 }

        // Left at its top, it starts there.
        scroll(shownGrid, to: 0)
        try await waitUntil("the top is known") { self.library.scrollPlaces.place(in: .root) == nil }
        hosting.rootView = AnyView(Text("A file"))
        try await waitUntil("the file is shown") { hosting.layoutSubtreeIfNeeded(); return self.scrollViews(in: hosting).isEmpty }
        hosting.rootView = libraryView(of: workspace)
        let gridAtItsTop = try await grid(in: hosting)
        XCTAssertLessThanOrEqual(gridAtItsTop.contentView.bounds.minY, 1)
    }

    /// Each grid answers for the folder it was made for: the one that leaves is updated with the next folder's tiles, and what it
    /// reported then opened that folder in the middle.
    func testAFolderAroundComesBackAtItsRowAndAFolderOpenedStartsAtItsTop() async throws {
        let names = (1...200).map { number in String(format: "Note %03d.md", number) }
        let files = Dictionary(uniqueKeysWithValues: (names + names.map { name in "Inner/" + name }).map { name in (name, "Text.") })
        let (workspace, _) = try await testBed.openedWorkspace(files: files)
        let hosting = shownLibrary(of: workspace)
        let inner = try VaultPath("Inner")

        let rootGrid = try await grid(in: hosting)
        scroll(rootGrid, to: 2_000)
        try await waitUntil("the row is known") { self.library.scrollPlaces.place(in: .root) != nil }
        hosting.layoutSubtreeIfNeeded()

        await library.show(inner)
        let innerGrid = try await grid(after: rootGrid, in: hosting)
        try await expectThroughout(seconds: 0.5, "the folder opened is at its top") { innerGrid.contentView.bounds.minY <= 1 }
        scroll(innerGrid, to: 1_000)
        try await waitUntil("the inner row is known") { self.library.scrollPlaces.place(in: inner) != nil }

        await library.show(.root)
        let rootAgain = try await grid(after: innerGrid, in: hosting)
        try await waitUntil("the folder around is at its row") { abs(rootAgain.contentView.bounds.minY - 2_000) < 260 }
        try await expectThroughout(seconds: 0.5, "it stays there") { abs(rootAgain.contentView.bounds.minY - 2_000) < 260 }

        await library.show(inner)
        let innerAgain = try await grid(after: rootAgain, in: hosting)
        try await expectThroughout(seconds: 0.5, "opened again it is at its top") { innerAgain.contentView.bounds.minY <= 1 }

        await library.show(.root, fromItsTop: true)
        let home = try await grid(after: innerAgain, in: hosting)
        try await expectThroughout(seconds: 0.5, "Home is the top") { home.contentView.bounds.minY <= 1 }
    }
}
#endif
