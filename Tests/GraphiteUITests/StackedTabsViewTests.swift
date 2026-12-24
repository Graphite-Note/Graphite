#if os(macOS)
import XCTest
import SwiftUI
import AppKit
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Stacked tabs, as Obsidian's "Stack tabs": the side's tabs side by side as sliding panes,
/// each with its document while its content shows.
@MainActor
final class StackedTabsViewTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        TabTestBed.close(windows)
        windows.removeAll()
    }

    func testStackedTabsShowTheNotesThatFitAndSlideTheChosenOneIntoView() async throws {
        let bed = try await TabTestBed.make(notes: ["First", "Second", "Third"], for: self)
        let window = TabTestBed.window(width: 1_400, showing: NavigationStack {
            WorkspacePanes(workspace: bed.workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        windows.append(window)
        try await waitUntil("the third note is shown") { TabTestBed.shownNoteTitles(in: window) == ["Third"] }

        bed.workspace.toggleStackedTabs()
        XCTAssertTrue(bed.workspace.layout.focusedGroup.isStacked)
        // 1,400 points hold the first pane whole and most of the second; the third waits at
        // the trailing edge as its spine.
        try await waitUntil("two panes show their notes") { TabTestBed.shownNoteTitles(in: window).count >= 2 }
        saveSnapshot(of: window, named: "stacked-tabs-third-active")
        let shownAfterStacking = TabTestBed.shownNoteTitles(in: window)
        XCTAssertTrue(shownAfterStacking.contains("Third"), "The active tab's pane slid into view: \(shownAfterStacking)")

        bed.workspace.activateTab(bed.tabs[0])
        // Once the row has slid back: the first pane whole, the third a spine at the trailing edge.
        try await waitUntil("the row slid back to the first note") {
            let shown = TabTestBed.shownNoteTitles(in: window)
            return shown.first == "First" && !shown.contains("Third")
        }
        saveSnapshot(of: window, named: "stacked-tabs-first-active")

        bed.workspace.toggleStackedTabs()
        try await waitUntil("one note is shown") { TabTestBed.shownNoteTitles(in: window) == ["First"] }
    }

    /// AppKit turned the slide back to where it began in about every second round when the panes were laid out during it,
    /// as they are just after stacking: the chosen tab stayed a spine and its note was not seen.
    func testATabChosenRightAfterStackingSlidesIntoViewEveryTime() async throws {
        for round in 1...4 {
            let bed = try await TabTestBed.make(notes: ["First", "Second", "Third"], for: self)
            let window = TabTestBed.window(width: 1_400, showing: NavigationStack {
                WorkspacePanes(workspace: bed.workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            })
            windows.append(window)
            try await waitUntil("the third note is shown in round \(round)") { TabTestBed.shownNoteTitles(in: window) == ["Third"] }
            bed.workspace.toggleStackedTabs()
            try await waitUntil("two panes show their notes in round \(round)") { TabTestBed.shownNoteTitles(in: window).count >= 2 }
            bed.workspace.activateTab(bed.tabs[0])
            try await waitUntil("the row slid back to the first note in round \(round)") {
                TabTestBed.layOut(window)
                let shown = TabTestBed.shownNoteTitles(in: window)
                return shown.first == "First" && !shown.contains("Third")
            }
            TabTestBed.close([window])
        }
    }

    /// The Mac's sidebar lies over the row's leading end, which starts under it: the row counted itself scrolled by the
    /// sidebar's width, and the active pane, its place on screen, stayed blank.
    func testTheActivePaneShowsBesideTheSidebar() async throws {
        let bed = try await TabTestBed.make(notes: ["First", "Second"], for: self)
        let controller = NSHostingController(rootView: NavigationSplitView {
            Text("Files").navigationSplitViewColumnWidth(300)
        } detail: {
            NavigationStack {
                WorkspacePanes(workspace: bed.workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            }
        })
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.setContentSize(CGSize(width: 1_280, height: 800))
        window.showInvisibly()
        windows.append(window)
        try await waitUntil("the second note is shown") { TabTestBed.shownNoteTitles(in: window) == ["Second"] }
        bed.workspace.toggleStackedTabs()
        try await waitUntil("both panes show their notes") { TabTestBed.shownNoteTitles(in: window) == ["First", "Second"] }
        let second = try XCTUnwrap(TabTestBed.textViews(in: window.contentView).first { textView in textView.string.hasPrefix("# Second") })
        try await waitUntil("the active pane slid into view whole") {
            TabTestBed.layOut(window)
            return second.convert(second.bounds, to: nil).maxX <= 1_280.5
        }
    }

    /// A click on a spine left the keyboard where it was; a click in a pane gives it to what was clicked.
    func testAClickedSpineGivesItsNoteTheKeyboard() async throws {
        let bed = try await TabTestBed.make(notes: ["First", "Second"], for: self)
        bed.workspace.toggleStackedTabs()
        let actions = bed.workspace.stackedTabActions(inGroup: bed.workspace.layout.focusedGroupID)
        let first = try XCTUnwrap(bed.workspace.document(for: bed.tabs[0]).markdownSession)
        actions.activate(bed.tabs[0])
        XCTAssertEqual(bed.workspace.layout.activeTab.id, bed.tabs[0])
        XCTAssertFalse(first.startsEditingWhenShown)
        actions.activate(bed.tabs[1])
        actions.choose(bed.tabs[0])
        XCTAssertEqual(bed.workspace.layout.activeTab.id, bed.tabs[0])
        XCTAssertTrue(first.startsEditingWhenShown)
    }

    func testAStackedSideKeepsItsTabsAndTheirOrder() async throws {
        let bed = try await TabTestBed.make(notes: ["First", "Second"], for: self)
        bed.workspace.toggleStackedTabs()
        XCTAssertEqual(bed.workspace.layout.focusedGroup.tabs.map(\.id), bed.tabs)
        XCTAssertEqual(bed.workspace.layout.saved.groups.first?.isStacked, true, "The stacking is saved with the layout.")
        bed.workspace.toggleStackedTabs()
        XCTAssertNil(bed.workspace.layout.saved.groups.first?.isStacked)
    }

    /// A picture of the window for a person to look at, when `GRAPHITE_SNAPSHOT_DIRECTORY` names a folder.
    private func saveSnapshot(of window: NSWindow, named name: String) {
        guard let directory = ProcessInfo.processInfo.environment["GRAPHITE_SNAPSHOT_DIRECTORY"], let contentView = window.contentView,
              let representation = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) else { return }
        contentView.cacheDisplay(in: contentView.bounds, to: representation)
        try? representation.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")) // A picture that cannot be written is only not looked at.
    }
}
#endif
