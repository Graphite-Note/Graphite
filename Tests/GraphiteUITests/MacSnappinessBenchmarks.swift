/**
 * File: MacSnappinessBenchmarks.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What a person at the Mac waits for that the view switching benchmarks leave out, timed in the whole window
 *              over a vault of the reported size: opening each kind of file, typing, resizing the window, a split, the
 *              palettes, search, the sidebar's panels and a second window.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
#if os(macOS)
import XCTest
import SwiftUI
import AppKit
import GraphiteCore
@testable import GraphiteUI
import GraphiteFixtures
import GraphiteTestSupport

/// The waits of `Docs/Snappiness-Mac-todo.md`, each made several times and printed as one line per scenario. They run only
/// when asked for:
/// `GRAPHITE_BENCHMARKS=1 swift test -c release -Xswiftc -enable-testing --filter PerformanceBenchmarkTests/testMac`.
/// `GRAPHITE_SNAPPINESS_VAULT=small` opens the small made-up vault instead, for a quick look, and
/// `GRAPHITE_SNAPPINESS_FILES=Tables.md,Tasks.base` opens only those files.
extension PerformanceBenchmarkTests {
    // MARK: Opening

    func testMacOpeningEachKindOfFile() async throws {
        let (workspace, _, quietWatch) = try await MacSnappinessWindow.open(for: self)
        let shortNote = try XCTUnwrap(workspace.layout.focusedGroup.tabs.first?.path)
        await workspace.open(shortNote, placement: .newTab)
        for file in MacSnappinessWindow.openedFiles {
            let path = try VaultPath("\(MacSnappinessWindow.releaseVaultFolder)/\(file)")
            var opening: [MainThreadQuietWatch.Measurement] = [], leaving: [MainThreadQuietWatch.Measurement] = []
            for _ in 0..<MacSnappinessWindow.roundCount {
                opening.append(try await quietWatch.measure({ Task { await workspace.open(path, placement: .currentTab) } }, until: { workspace.selection == path }))
                leaving.append(try await quietWatch.measure({ Task { await workspace.open(shortNote, placement: .currentTab) } },
                                                            until: { workspace.selection == shortNote }))
            }
            MainThreadQuietWatch.report(scenario: "open:\(file.replacingOccurrences(of: " ", with: "_"))", shape: MacSnappinessWindow.shape, measurements: opening)
            MainThreadQuietWatch.report(scenario: "leave:\(file.replacingOccurrences(of: " ", with: "_"))", shape: MacSnappinessWindow.shape, measurements: leaving)
        }
    }

    // MARK: Typing, scrolling and resizing

    func testMacTypingInTheWholeWindow() async throws {
        let (workspace, window, quietWatch) = try await MacSnappinessWindow.open(for: self)
        for file in ["Release/Start here.md", OwnerShapedVault.longLecturePath] {
            let path = try VaultPath(file)
            _ = try await quietWatch.measure({ Task { await workspace.open(path, placement: .currentTab) } }, until: { workspace.selection == path })
            let session = try XCTUnwrap(workspace.markdownSession)
            for viewMode in [NoteViewMode.livePreview, .source] {
                _ = try await quietWatch.measure { session.viewMode = viewMode }
                let editor = try XCTUnwrap(MacSnappinessWindow.editor(in: window))
                window.makeFirstResponder(editor)
                let paragraph = (editor.string as NSString).range(of: "\n\n", options: [], range: NSRange(location: editor.string.utf16.count / 3, length: editor.string.utf16.count / 3))
                editor.setSelectedRange(NSRange(location: paragraph.location, length: 0))
                editor.scrollRangeToVisible(editor.selectedRange())
                _ = try await quietWatch.measure {}
                let typing = BenchmarkMeasurement(scenario: "type:\(path.stem.replacingOccurrences(of: " ", with: "_")):\(viewMode)", run: 1)
                for character in " The inverter's delay grows with its load, and with it the energy of each transition." {
                    await typing.measureFrame {
                        editor.insertText(String(character), replacementRange: editor.selectedRange())
                        window.layoutIfNeeded()
                        window.displayIfNeeded()
                    }
                }
                typing.finish()
            }
            try await session.save()
        }
    }

    func testMacResizingTheWindow() async throws {
        let (workspace, window, quietWatch) = try await MacSnappinessWindow.open(for: self)
        let session = try XCTUnwrap(workspace.markdownSession)
        for viewMode in [NoteViewMode.livePreview, .reading] {
            _ = try await quietWatch.measure { session.viewMode = viewMode }
            for round in 1...3 {
                let resizing = BenchmarkMeasurement(scenario: "resize:\(viewMode)", run: round)
                for step in Array(0..<30) + Array((0..<30).reversed()) {
                    await resizing.measureFrame {
                        window.setContentSize(NSSize(width: 1_440 - CGFloat(step) * 12, height: 900 - CGFloat(step) * 4))
                        window.layoutIfNeeded()
                        window.displayIfNeeded()
                    }
                }
                resizing.finish()
            }
        }
    }

    // MARK: Splits, panels, search and palettes

    func testMacSplitsAndPanels() async throws {
        let (workspace, window, quietWatch) = try await MacSnappinessWindow.open(for: self)
        let shortNote = try XCTUnwrap(workspace.layout.focusedGroup.tabs.first?.path)
        var splitting: [MainThreadQuietWatch.Measurement] = [], joining: [MainThreadQuietWatch.Measurement] = []
        for _ in 0..<MacSnappinessWindow.roundCount {
            splitting.append(try await quietWatch.measure({ Task { await workspace.open(shortNote, placement: .otherGroup) } },
                                                          until: { workspace.layout.groups.count == 2 }))
            let otherGroup = try XCTUnwrap(workspace.layout.groups.last?.id)
            joining.append(try await quietWatch.measure({ Task { await workspace.closeGroup(otherGroup) } }, until: { workspace.layout.groups.count == 1 }))
        }
        MainThreadQuietWatch.report(scenario: "split-open", shape: MacSnappinessWindow.shape, measurements: splitting)
        MainThreadQuietWatch.report(scenario: "split-close", shape: MacSnappinessWindow.shape, measurements: joining)
        for panel in SidebarPanel.allCases where panel != .files {
            var showing: [MainThreadQuietWatch.Measurement] = [], leaving: [MainThreadQuietWatch.Measurement] = []
            for _ in 0..<MacSnappinessWindow.roundCount {
                showing.append(try await quietWatch.measure { workspace.deviceDefaults.set(panel.rawValue, forKey: SidebarPanelSettingKey.panel) })
                leaving.append(try await quietWatch.measure { workspace.deviceDefaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel) })
            }
            MainThreadQuietWatch.report(scenario: "panel:\(panel.rawValue)", shape: MacSnappinessWindow.shape, measurements: showing)
            MainThreadQuietWatch.report(scenario: "panel-back-from:\(panel.rawValue)", shape: MacSnappinessWindow.shape, measurements: leaving)
        }
        let folder = try VaultPath("Attachments/Batch 1")
        var expanding: [MainThreadQuietWatch.Measurement] = [], folding: [MainThreadQuietWatch.Measurement] = []
        let foldedRows = MacSnappinessWindow.fileTree(in: window)?.numberOfRows ?? 0
        for _ in 0..<MacSnappinessWindow.roundCount {
            expanding.append(try await quietWatch.measure({ workspace.expandedFolders.insert(folder) },
                                                          until: { (MacSnappinessWindow.fileTree(in: window)?.numberOfRows ?? 0) > foldedRows + 500 }))
            folding.append(try await quietWatch.measure({ workspace.expandedFolders.remove(folder) },
                                                        until: { (MacSnappinessWindow.fileTree(in: window)?.numberOfRows ?? .max) <= foldedRows }))
        }
        MainThreadQuietWatch.report(scenario: "folder-expand", shape: MacSnappinessWindow.shape, measurements: expanding)
        MainThreadQuietWatch.report(scenario: "folder-collapse", shape: MacSnappinessWindow.shape, measurements: folding)
    }

    func testMacSearching() async throws {
        let (workspace, _, quietWatch) = try await MacSnappinessWindow.open(for: self)
        var searching: [MainThreadQuietWatch.Measurement] = [], narrowing: [MainThreadQuietWatch.Measurement] = [], clearing: [MainThreadQuietWatch.Measurement] = []
        for _ in 0..<MacSnappinessWindow.roundCount {
            searching.append(try await quietWatch.measure({ workspace.searchQuery = "inverter" }, until: { !workspace.searchResults.isEmpty }))
            let earlierResults = workspace.searchResults.map(\.path)
            narrowing.append(try await quietWatch.measure({ workspace.searchQuery = "lecture" }, until: { workspace.searchResults.map(\.path) != earlierResults }))
            clearing.append(try await quietWatch.measure({ workspace.searchQuery = "" }, until: { workspace.searchResults.isEmpty }))
        }
        MainThreadQuietWatch.report(scenario: "search-first", shape: MacSnappinessWindow.shape, measurements: searching)
        MainThreadQuietWatch.report(scenario: "search-next", shape: MacSnappinessWindow.shape, measurements: narrowing)
        MainThreadQuietWatch.report(scenario: "search-clear", shape: MacSnappinessWindow.shape, measurements: clearing)
    }

    // MARK: Launching

    /// The app opened again with the vault used last: a window with the root view, then the vault, its tabs and the long
    /// lecture in front. Each round is a new launch on the same device; the process itself is already running, so the
    /// system's own work of starting an app is not in these numbers.
    func testMacLaunchingWithTheLastVault() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "Launching", for: self).root
        let notes = try MacSnappinessWindow.shape.write(into: vault)
        let lastNote = try XCTUnwrap(notes.last)
        let firstLaunch = device.makeWorkspace()
        firstLaunch.preferences.library.presentation = .list
        try await firstLaunch.openFolderAsVault(vault)
        try await waitUntil("the vault's index is built", timeoutSeconds: 300) { firstLaunch.hasCompletedIndexScan && !firstLaunch.isIndexing }
        for (tabNumber, path) in notes.enumerated() {
            await firstLaunch.open(path, placement: tabNumber == 0 ? .currentTab : .newTab)
        }
        var launching: [MainThreadQuietWatch.Measurement] = [], windowTimes: [String] = []
        for _ in 0..<MacSnappinessWindow.roundCount {
            let windowStart = ContinuousClock.now
            let workspace = device.makeWorkspace()
            let window = try ViewSwitchingWindow.host(GraphiteRootView(workspace: workspace), for: self)
            window.layoutIfNeeded()
            window.displayIfNeeded()
            windowTimes.append(String(format: "%.0f", windowStart.duration(to: .now) / .milliseconds(1)))
            let quietWatch = MainThreadQuietWatch(window: window, quietStepsToStop: MacSnappinessWindow.quietStepsToStop)
            var hasShownText = false
            launching.append(try await quietWatch.measure({ Task { await workspace.restoreVault() } }, until: {
                // The window is searched for its editor only until the text is there: a search at each poll is work of its own.
                if !hasShownText, workspace.selection == lastNote { hasShownText = MacSnappinessWindow.editor(in: window)?.string.isEmpty == false }
                return hasShownText
            }))
            window.contentViewController = nil
            window.close()
        }
        print("GRAPHITE-BENCH scenario=launch-window \(MacSnappinessWindow.shape.description) window_ms=\(windowTimes.joined(separator: "/"))")
        MainThreadQuietWatch.report(scenario: "launch-last-vault", shape: MacSnappinessWindow.shape, measurements: launching)
    }

    // MARK: Windows and views of the whole vault

    func testMacASecondWindowAndTheGraph() async throws {
        let (workspace, _, quietWatch) = try await MacSnappinessWindow.open(for: self)
        var graph: [MainThreadQuietWatch.Measurement] = [], back: [MainThreadQuietWatch.Measurement] = []
        let longLectureTab = try XCTUnwrap(workspace.layout.tabID(showing: try VaultPath(OwnerShapedVault.longLecturePath)))
        for _ in 0..<MacSnappinessWindow.roundCount {
            graph.append(try await quietWatch.measure { workspace.showGraph() })
            back.append(try await quietWatch.measure { workspace.activateTab(longLectureTab) })
        }
        MainThreadQuietWatch.report(scenario: "graph-open", shape: MacSnappinessWindow.shape, measurements: graph)
        MainThreadQuietWatch.report(scenario: "graph-leave", shape: MacSnappinessWindow.shape, measurements: back)
        var opening: [MainThreadQuietWatch.Measurement] = []
        for _ in 0..<MacSnappinessWindow.roundCount {
            var secondWindow: NSWindow?
            opening.append(try await quietWatch.measure({ secondWindow = try? ViewSwitchingWindow.host(GraphiteRootView(workspace: workspace), for: self) },
                                                        until: { secondWindow != nil }))
            secondWindow?.contentViewController = nil
            secondWindow?.close()
        }
        MainThreadQuietWatch.report(scenario: "second-window-root-view", shape: MacSnappinessWindow.shape, measurements: opening)
    }
}

/// The window these benchmarks use, over the made-up vault with the release vault's files in a folder of their own.
@MainActor
private enum MacSnappinessWindow {
    static let roundCount = 5
    /// A fifth of a second without work ends each measurement, so a run of one test takes about a minute.
    static let quietStepsToStop = 40
    static let releaseVaultFolder = "Release"
    /// One file of each kind, from `Tests/ReleaseVault`.
    private static let everyKindOfFile = [
        "Start here.md", "README.md", "Tables.md", "Pictures.md", "Math.md", "Callouts.md", "Diagrams/Flowcharts and sequences.md",
        "Lectures/Long lecture.md", "PDFs/PDF embeds.md", "PDFs/Lecture slides.pdf", "Notebooks/Lab notebook.pdf", "Canvas/Course map.canvas",
        "Tasks.base", "Gallery.base", "Places.base",
    ]

    static var openedFiles: [String] {
        ProcessInfo.processInfo.environment["GRAPHITE_SNAPPINESS_FILES"].map { names in names.split(separator: ",").map(String.init) } ?? everyKindOfFile
    }

    static var shape: OwnerShapedVault {
        ProcessInfo.processInfo.environment["GRAPHITE_SNAPPINESS_VAULT"] == "small" ? .small : .ownersSize
    }

    /// The window in List mode, the long lecture in front.
    static func open(for testCase: XCTestCase) async throws -> (WorkspaceModel, NSWindow, MainThreadQuietWatch) {
        let (workspace, window) = try await ViewSwitchingWindow.open(shape, for: testCase) { vault in
            try FileManager.default.copyItem(at: FixtureFolders.releaseVault, to: vault.appendingPathComponent(releaseVaultFolder))
        }
        let quietWatch = MainThreadQuietWatch(window: window, quietStepsToStop: quietStepsToStop)
        _ = try await quietWatch.measure { workspace.preferences.library.presentation = .list }
        return (workspace, window, quietWatch)
    }

    static func editor(in window: NSWindow) -> MarkdownMacTextView? {
        func find(in view: NSView) -> MarkdownMacTextView? { (view as? MarkdownMacTextView) ?? view.subviews.lazy.map(find).first { found in found != nil } ?? nil }
        return window.contentView.flatMap(find)
    }

    private static weak var foundFileTree: FileTreeOutlineView?

    /// Found once: walking the window's views at each poll keeps the main thread busy (`ViewSwitchingBenchmarks`).
    static func fileTree(in window: NSWindow) -> FileTreeOutlineView? {
        if let foundFileTree, foundFileTree.window === window { return foundFileTree }
        func find(in view: NSView) -> FileTreeOutlineView? { (view as? FileTreeOutlineView) ?? view.subviews.lazy.map(find).first { found in found != nil } ?? nil }
        foundFileTree = window.contentView.flatMap(find)
        return foundFileTree
    }
}
#endif
