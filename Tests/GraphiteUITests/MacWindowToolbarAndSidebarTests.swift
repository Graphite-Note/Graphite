/**
 * File: MacWindowToolbarAndSidebarTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: The Mac's window at an ordinary size: the sidebar opens at its own width, the toolbar sends none of its
 *              items into the overflow menu (») with the sidebar shown or hidden, and the documents keep a minimum
 *              width that sets the window's.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-11-28 in a window about 1,000 points wide: with the sidebar hidden, the toolbar showed the Graph View button
/// beside the window's buttons and put New Note, Files Options and the sidebar's own toggle in the overflow menu (»).
/// Seen again 2026-12-07 in a new window 1,200 points wide with the sidebar shown: the sidebar opened at 165 points,
/// AppKit's own minimum, because its column width did not reach the split view, and its part of the toolbar sent New
/// Note, Files Options and Hide Sidebar into ». New Note now stays in the documents' toolbar, and Files Options sits
/// beside the sidebar's panel buttons (Docs/Mac-UX-todo.md section 1).
@MainActor
final class MacWindowToolbarAndSidebarTests: XCTestCase {
    func testTheSidebarOpensAtItsOwnWidthAndNoToolbarItemOverflowsShownOrHidden() async throws {
        let vault = try TemporaryVault.make(prefix: "MacWindowToolbar", for: self).root
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        window.setContentSize(NSSize(width: 1_200, height: 820))
        try await waitUntil("New Note is in the toolbar") {
            window.layoutIfNeeded()
            return Self.labels(in: window).contains("New Note")
        }
        let sidebar = try XCTUnwrap(Self.splitViewController(in: window)?.splitViewItems.first, "The window shows a split view.")
        XCTAssertEqual(sidebar.minimumThickness, 260, "The column's width reaches AppKit's split view.")
        XCTAssertEqual(sidebar.maximumThickness, 480)
        XCTAssertGreaterThanOrEqual(sidebar.viewController.view.frame.width, 260)
        XCTAssertFalse(Self.labels(in: window).contains("Files Options"), "Files Options is beside the panels: \(Self.labels(in: window))")
        let sidebarWidth = sidebar.viewController.view.frame.width
        try await waitUntil("New Note is over the documents") {
            window.layoutIfNeeded()
            return Self.minX(of: "New Note", in: window).map { x in x >= sidebarWidth } == true
        }
        XCTAssertTrue(try Self.index(of: "New Note", in: window) < Self.index(of: "Back", in: window),
                      "New Note is in the documents' toolbar, before Back: \(Self.labels(in: window))")
        Self.assertTheBarLeavesOutGraphViewAndRecordLecture(in: window, moment: "with the sidebar shown")
        try await Self.waitUntilNothingOverflows(in: window, moment: "with the sidebar shown")
        XCTAssertGreaterThanOrEqual(window.contentMinSize.width, 260 + DocumentToolbarLayout.minimumMacDetailWidthForToolbarControls,
                                    "The window is never narrower than the sidebar and the documents' controls.")

        try Self.toggleSidebar(in: window)
        try await waitUntil("the hidden sidebar leaves New Note before Back") {
            window.layoutIfNeeded()
            return Self.minX(of: "New Note", in: window).map { x in x < sidebarWidth } == true
        }
        XCTAssertTrue(try Self.index(of: "New Note", in: window) < Self.index(of: "Back", in: window), "New Note, then Back: \(Self.labels(in: window))")
        Self.assertTheBarLeavesOutGraphViewAndRecordLecture(in: window, moment: "with the sidebar hidden")
        try await Self.waitUntilNothingOverflows(in: window, moment: "with the sidebar hidden")

        try Self.toggleSidebar(in: window)
        try await waitUntil("the shown sidebar leaves New Note over the documents") {
            window.layoutIfNeeded()
            return Self.minX(of: "New Note", in: window).map { x in x >= sidebarWidth } == true
        }
        XCTAssertEqual(Self.labels(in: window).filter { label in label == "New Note" }.count, 1, "One New Note: \(Self.labels(in: window))")
    }

    /// The word count under the title went when the note was renamed, and came back only once something was typed.
    func testTheWordCountStaysUnderTheTitleOfARenamedNote() async throws {
        let vault = try TemporaryVault.make(prefix: "MacWordCount", for: self).root
        try Data("Two words\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        try await waitUntil("the count is under the note's title") {
            window.layoutIfNeeded()
            return window.title.hasPrefix("Note") && window.subtitle.contains("2 words")
        }
        // A rename asked for before the vault has been read is refused, as its links are not known yet.
        try await waitUntil("the vault has been read") { workspace.indexScan.hasFinished }

        await workspace.rename(try VaultPath("Note.md"), to: "Renamed")
        XCTAssertNil(workspace.errorMessage)

        try await waitUntil("the window has the new title") {
            window.layoutIfNeeded()
            return window.title.hasPrefix("Renamed")
        }
        try await waitUntil("the count is under the new title") {
            window.layoutIfNeeded()
            return window.subtitle.contains("2 words")
        }
        XCTAssertEqual(workspace.selection?.rawValue, "Renamed.md", "The window shows “\(window.title)” and “\(window.subtitle)”.")
    }

    /// With two notes side by side the window showed no word count at all: the note out of focus gave an empty one.
    func testTheWordCountOfTheNoteInFocusShowsBesideAnotherNote() async throws {
        let vault = try TemporaryVault.make(prefix: "MacWordCountBesideANote", for: self).root
        try Data("Two words\n".utf8).write(to: vault.appendingPathComponent("Two.md"))
        try Data("These are four words\n".utf8).write(to: vault.appendingPathComponent("Four.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Two.md"), placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        func waitForCount(_ count: String) async throws {
            try await waitUntil("the window shows \(count)") {
                window.layoutIfNeeded()
                return window.subtitle.contains(count)
            }
        }
        try await waitForCount("2 words")
        let firstTab = workspace.layout.activeTab.id

        workspace.splitRight()
        await workspace.open(try VaultPath("Four.md"), placement: .currentTab)
        try await waitForCount("4 words")
        workspace.activateTab(firstTab)
        try await waitForCount("2 words")
    }

    /// Over the graph, an empty tab or no tab at all, the window and the Window menu went on naming the note shown before.
    func testTheWindowNamesTheViewOrTheVaultWhenItShowsNoFile() async throws {
        let vault = try TemporaryVault.make(prefix: "MacWindowTitle", for: self).root
        try Data("Two words\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        let note = try VaultPath("Note.md")
        await workspace.open(note, placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        func waitForTitle(_ title: String) async throws {
            try await waitUntil("the window is called \(title)") {
                window.layoutIfNeeded()
                return window.title == title
            }
        }
        try await waitForTitle("Note")

        workspace.openNewTab()
        try await waitForTitle(vault.lastPathComponent)

        await workspace.open(note, placement: .currentTab)
        try await waitForTitle("Note")
        workspace.showGraph()
        try await waitForTitle("Graph View")
        XCTAssertNil(workspace.selection, "The graph is in front of no file.")

        await workspace.open(note, placement: .newTab)
        try await waitForTitle("Note")
    }

    /// Seen 2026-12-25: a launch made New Note, Back, Forward and More, took all four out, made them again, and took More out
    /// for the note's own controls. Each time AppKit laid the whole toolbar out, before the note's text could show.
    func testALaunchMakesTheDocumentControlsOnce() async throws {
        let vault = try TemporaryVault.make(prefix: "MacToolbarLaunch", files: ["Note.md": "# Note"], for: self).root
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let before = device.makeWorkspace()
        before.preferences.library.presentation = .list
        try await before.openFolderAsVault(vault)
        await before.open(try VaultPath("Note.md"), placement: .currentTab)

        let changes = ToolbarChanges { window in Self.showsNote("# Note", in: window) }
        defer { changes.stop() }
        // The time stands still: on a busy Mac the note took longer than the half second the toolbar waits for it.
        let workspace = WorkspaceModel(processServices: device.makeServices(), clock: ManualClock())
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        window.setContentSize(NSSize(width: 1_200, height: 820))
        try await waitUntil("the note's controls are in the toolbar") {
            window.layoutIfNeeded()
            return Set(["New Note", "Back", "Forward", "Format", "More"]).isSubset(of: Self.labels(in: window))
        }
        XCTAssertEqual(changes.added.filter { label in ["New Note", "Back", "Forward", "More"].contains(label) }.sorted(),
                       ["Back", "Forward", "More", "New Note"], "Each once.")
        XCTAssertEqual(changes.removed, [], "Nothing is taken out again.")
        XCTAssertEqual(changes.addedBeforeTheNote.filter { label in ["New Note", "Back", "Forward", "Format", "More"].contains(label) }, [],
                       "The note's text is there first: making the controls takes longer than drawing it.")
    }

    /// A window opened to show a file made its controls for the empty tab it began with, and again for the file.
    func testANewWindowForANoteMakesTheDocumentControlsOnceAndAfterIt() async throws {
        let vault = try TemporaryVault.make(prefix: "MacToolbarNewWindow", files: ["Note.md": "# Note"], for: self).root
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let firstWindow = device.makeWorkspace()
        firstWindow.preferences.library.presentation = .list
        try await firstWindow.openFolderAsVault(vault)
        let content = GraphiteWindowContent.showing(try VaultPath("Note.md"), inVault: firstWindow.currentVaultIdentifier)
        device.defaults.set(true, forKey: "GraphiteWelcomeTourShown") // a normal launch would offer the tour over the window

        let changes = ToolbarChanges { window in Self.showsNote("# Note", in: window) }
        defer { changes.stop() }
        // The time stands still, as in the launch above.
        let workspace = WorkspaceModel(processServices: device.makeServices(), clock: ManualClock())
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace, launchMode: .normal, windowContent: .constant(content)), for: self)
        window.setContentSize(NSSize(width: 1_200, height: 820))
        try await waitUntil("the note's controls are in the toolbar") {
            window.layoutIfNeeded()
            return Set(["New Note", "Back", "Forward", "Format", "More"]).isSubset(of: Self.labels(in: window))
        }
        XCTAssertEqual(changes.added.filter { label in ["New Note", "Back", "Forward", "More"].contains(label) }.sorted(),
                       ["Back", "Forward", "More", "New Note"], "Each once.")
        XCTAssertEqual(changes.removed, [], "Nothing is taken out again.")
        XCTAssertEqual(changes.addedBeforeTheNote.filter { label in ["New Note", "Back", "Forward", "Format", "More"].contains(label) }, [])
    }

    /// The controls come with whatever the tab shows of its file. The clock stands still, so the half second that ends the wait for
    /// a slow file never passes here.
    func testALaunchOnACanvasOrAFileThatCannotBeOpenedHasItsControls() async throws {
        for (name, content) in [("Board.canvas", #"{"nodes":[],"edges":[]}"#), ("Unreadable.md", "# Note")] {
            let vault = try TemporaryVault.make(prefix: "MacToolbarLaunchOther", files: [name: content], for: self).root
            let device = try IsolatedWorkspaceDevice.make(for: self)
            let before = device.makeWorkspace()
            before.preferences.library.presentation = .list
            try await before.openFolderAsVault(vault)
            await before.open(try VaultPath(name), placement: .currentTab)
            // Saved in UTF-16 by another app while Graphite is closed.
            if name == "Unreadable.md" { try Data([0xFF, 0xFE, 0x41, 0x00]).write(to: vault.appendingPathComponent(name)) }

            let workspace = WorkspaceModel(processServices: device.makeServices(), clock: ManualClock())
            let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
            window.setContentSize(NSSize(width: 1_200, height: 820))
            try await waitUntil("the controls are in the toolbar over \(name)") {
                window.layoutIfNeeded()
                return Set(["New Note", "Back", "Forward", "More"]).isSubset(of: Self.labels(in: window))
            }
            XCTAssertEqual(workspace.layout.activeTab.path?.rawValue, name)
            XCTAssertEqual(workspace.activeDocument.loadFailure != nil, name == "Unreadable.md")
        }
    }

    /// Seen 2026-12-14: an empty tab's More drew a ▾ beside its symbol, where the note's, the PDF's and the canvas's draw
    /// none (Docs/Mac-UX-todo.md section 14).
    func testAnEmptyTabsMoreMenuDrawsNoArrow() async throws {
        let vault = try TemporaryVault.make(prefix: "MacWindowToolbarEmptyTab", for: self).root
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        workspace.openNewTab()
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        window.setContentSize(NSSize(width: 1_200, height: 820))
        try await waitUntil("More is in the toolbar") {
            window.layoutIfNeeded()
            return Self.labels(in: window).contains("More")
        }
        let more = try XCTUnwrap(window.toolbar?.items.first { item in item.label == "More" }?.view, "More has a view in the toolbar.")
        // A round button, as wide as it is tall: the ▾ made it wider.
        XCTAssertLessThanOrEqual(more.fittingSize.width, more.fittingSize.height + 1, "No arrow beside More's symbol: \(more.fittingSize)")
    }

    /// Seen 2026-12-12: Graph View stood at the leading edge, before the sidebar's toggle, and Record Lecture was on every
    /// note's bar. The graph opens from View › Graph View and a recording starts from Tools (Docs/Mac-UX-todo.md section 13).
    private static func assertTheBarLeavesOutGraphViewAndRecordLecture(in window: NSWindow, moment: String) {
        XCTAssertFalse(labels(in: window).contains("Graph View"), "No Graph View \(moment): \(labels(in: window))")
        XCTAssertFalse(labels(in: window).contains("Record Lecture"), "No Record Lecture \(moment): \(labels(in: window))")
    }

    /// Seen 2026-12-10 in a narrow window: while the note was written, AppKit folded More, the bar's last items, into »,
    /// while Format and Insert stayed, so More was beside the view control while reading and gone while writing.
    func testANarrowWindowFoldsFormatAndInsertBeforeMore() async throws {
        let vault = try TemporaryVault.make(prefix: "MacToolbarMore", for: self).root
        try Data("# Note\n".utf8).write(to: vault.appendingPathComponent("Note.md"))
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        window.setContentSize(NSSize(width: 1_200, height: 820))
        try await waitUntil("the note's Format menu is in the toolbar") {
            window.layoutIfNeeded()
            return Self.labels(in: window).contains("Format")
        }
        window.setContentSize(NSSize(width: window.contentMinSize.width, height: 820))
        // Since 2026-12-12 the bar has no Graph View and no Record Lecture, and the narrowest window may show every item:
        // whatever folds, More stays.
        try await waitUntil("the narrow bar keeps More: \(Self.labels(in: window))") {
            window.layoutIfNeeded()
            return Self.minX(of: "More", in: window) != nil
        }
        window.layoutIfNeeded()
        XCTAssertNotNil(Self.minX(of: "More", in: window), "More stays in view: \(Self.labels(in: window))")
        // New Note has no entry in » (`NewDocumentMenuButton`), so it has to stay in view at the window's smallest size.
        XCTAssertNotNil(Self.minX(of: "New Note", in: window), "New Note stays in view: \(Self.labels(in: window))")
    }

    /// Whether a note's editor in `window` holds `text` and has a height.
    private static func showsNote(_ text: String, in window: NSWindow) -> Bool {
        func hasNote(_ view: NSView) -> Bool {
            if let textView = view as? NSTextView, !textView.isFieldEditor, textView.string == text, textView.frame.height > 0 { return true }
            return view.subviews.contains(where: hasNote)
        }
        return window.contentView.map(hasNote) ?? false
    }

    /// The names of the toolbar items that come and go while a test runs.
    @MainActor private final class ToolbarChanges: NSObject {
        private(set) var added: [String] = []
        private(set) var removed: [String] = []
        /// The items that came before a window had drawn the note.
        private(set) var addedBeforeTheNote: [String] = []
        private var hasDrawnNote = false
        private var drawingObserver: CFRunLoopObserver?

        init(showsNote: @escaping @MainActor (NSWindow) -> Bool) {
            super.init()
            // After Core Animation has drawn what this turn of the run loop changed (its own observer has the order 2,000,000).
            let beforeRest = CFRunLoopActivity.beforeWaiting.rawValue
            drawingObserver = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, beforeRest, true, 2_000_001) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    if let self, !self.hasDrawnNote, NSApp.windows.contains(where: showsNote) { self.hasDrawnNote = true }
                }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), drawingObserver, .commonModes)
            NotificationCenter.default.addObserver(self, selector: #selector(itemComes(_:)), name: NSToolbar.willAddItemNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(itemGoes(_:)), name: NSToolbar.didRemoveItemNotification, object: nil)
        }

        @objc private func itemComes(_ notification: Notification) {
            added.append(Self.label(in: notification))
            if !hasDrawnNote { addedBeforeTheNote.append(Self.label(in: notification)) }
        }

        @objc private func itemGoes(_ notification: Notification) { removed.append(Self.label(in: notification)) }

        func stop() {
            if let drawingObserver { CFRunLoopObserverInvalidate(drawingObserver) }
        }

        private static func label(in notification: Notification) -> String {
            (notification.userInfo?["item"] as? NSToolbarItem)?.label ?? ""
        }
    }

    /// An item in the overflow menu has no view in the window, and the menu's button is there only while items overflow.
    /// AppKit can leave the » button up for one layout pass after the items fit again, with no item clipped.
    private static func waitUntilNothingOverflows(in window: NSWindow, moment: String) async throws {
        try await waitUntil("New Note is in the bar \(moment)") {
            window.layoutIfNeeded()
            return ["New Note"].allSatisfy { label in window.toolbar?.items.first { item in item.label == label }?.view?.window === window }
        }
        try await waitUntil("no item overflows \(moment)", timeoutSeconds: 2) {
            window.layoutIfNeeded()
            return overflowButton(in: window) == nil
        }
        XCTAssertNil(overflowButton(in: window), "No item overflows \(moment): \(labels(in: window))")
    }

    private static func labels(in window: NSWindow) -> [String] {
        (window.toolbar?.items ?? []).map { item in item.label.isEmpty ? item.itemIdentifier.rawValue : item.label }
    }

    private static func index(of label: String, in window: NSWindow) throws -> Int {
        try XCTUnwrap(window.toolbar?.items.firstIndex { item in item.label == label }, "\(label) is in the toolbar: \(labels(in: window))")
    }

    /// Where the item SwiftUI names `label` starts in the window, nil while it has no view in it (in the overflow menu).
    private static func minX(of label: String, in window: NSWindow) -> CGFloat? {
        guard let view = window.toolbar?.items.first(where: { item in item.label == label })?.view, view.window === window else { return nil }
        return view.convert(view.bounds, to: nil).minX
    }

    /// As the sidebar's toggle does, which a test window, hosted without the app's scene, has not in its toolbar.
    private static func toggleSidebar(in window: NSWindow) throws {
        try XCTUnwrap(splitViewController(in: window), "The window shows a split view.").toggleSidebar(nil)
    }

    private static func splitViewController(in window: NSWindow) -> NSSplitViewController? {
        var views = [window.contentView].compactMap { $0 }
        while let view = views.popLast() {
            if let splitView = view as? NSSplitView, let controller = splitView.delegate as? NSSplitViewController { return controller }
            views.append(contentsOf: view.subviews)
        }
        return nil
    }

    /// AppKit's » button, which it adds to the toolbar's view while items do not fit.
    private static func overflowButton(in window: NSWindow) -> NSView? {
        var views = [window.contentView?.superview].compactMap { $0 }
        while let view = views.popLast() {
            if String(describing: type(of: view)).contains("ClippedItemsIndicator"), !view.isHiddenOrHasHiddenAncestor { return view }
            views.append(contentsOf: view.subviews)
        }
        return nil
    }
}
#endif
