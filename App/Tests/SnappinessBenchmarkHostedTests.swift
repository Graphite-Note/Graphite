/**
 * File: SnappinessBenchmarkHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: What a person waits for on the iPhone and the iPad, timed over the window's real root view: opening each
 *              kind of file, coming back to the list, tabs, view modes, search and the sidebar's panels.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import UIKit
import GraphiteCore
@testable import GraphiteUI

/// Times one interaction frame by frame from the moment it is made. A display link asks each milestone once a frame, so a
/// milestone's time is that of the frame a person sees it in, and a frame that comes late shows as late.
@MainActor
final class InteractionFrameWatch: NSObject {
    struct Milestone {
        let name: String
        let isReached: @MainActor () -> Bool
    }

    struct Measurement {
        /// Milliseconds from the interaction to the first frame at which each milestone held, by milestone name.
        var milestones: [String: Double] = [:]
        /// Milliseconds until the last frame that came late or drew after a busy main thread.
        var settled = 0.0
        /// The longest wait between two frames, in milliseconds.
        var longestFrame = 0.0
        /// Frames that came more than half a refresh late.
        var lateFrames = 0
        /// The main thread's own processor time until the interaction settled, in milliseconds.
        var mainThreadProcessor = 0.0
    }

    private static let quietFramesToStop = 24
    private static let timeoutSeconds = 12.0
    private var milestones: [Milestone] = []
    private var measurement = Measurement()
    private var start: CFTimeInterval = 0
    private var previousFrame: CFTimeInterval = 0
    private var processorStart = 0.0
    private var processorAtPreviousFrame = 0.0
    private var quietFrames = 0
    private var continuation: CheckedContinuation<Void, Never>?

    func measure(until milestones: [Milestone], _ interaction: () -> Void) async -> Measurement {
        self.milestones = milestones
        measurement = Measurement()
        quietFrames = 0
        processorStart = ProcessResourceUsage.mainThreadProcessorSeconds()
        processorAtPreviousFrame = processorStart
        start = CACurrentMediaTime()
        previousFrame = start
        interaction()
        let displayLink = CADisplayLink(target: self, selector: #selector(frameArrived))
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        displayLink.add(to: .main, forMode: .common)
        await withCheckedContinuation { continuation in self.continuation = continuation }
        displayLink.invalidate()
        return measurement
    }

    @objc private func frameArrived(_ displayLink: CADisplayLink) {
        let now = CACurrentMediaTime()
        let elapsed = (now - start) * 1_000
        let frameLength = (now - previousFrame) * 1_000
        let processor = ProcessResourceUsage.mainThreadProcessorSeconds()
        let frameProcessor = (processor - processorAtPreviousFrame) * 1_000
        previousFrame = now
        processorAtPreviousFrame = processor
        measurement.longestFrame = max(measurement.longestFrame, frameLength)
        let isLate = frameLength > 25
        if isLate { measurement.lateFrames += 1 }
        for milestone in milestones where measurement.milestones[milestone.name] == nil && milestone.isReached() {
            measurement.milestones[milestone.name] = elapsed
        }
        let isBusy = isLate || frameProcessor > 6 || measurement.milestones.count < milestones.count
        if isBusy {
            measurement.settled = elapsed
            measurement.mainThreadProcessor = (processor - processorStart) * 1_000
        }
        quietFrames = isBusy ? 0 : quietFrames + 1
        if quietFrames >= Self.quietFramesToStop || elapsed > Self.timeoutSeconds * 1_000 {
            continuation?.resume()
            continuation = nil
        }
    }
}

/// Does one step of a steady interaction, as a scroll or typing, each frame and records how long each frame took and how
/// long the main thread worked in it.
@MainActor
final class SteadyFrameWork: NSObject {
    struct Result {
        var frameMilliseconds: [Double] = []
        var workMilliseconds: [Double] = []

        /// The median, the 95th percentile and the longest of each, and how many frames came more than half a refresh late.
        var summary: String {
            func spread(_ values: [Double]) -> String {
                guard !values.isEmpty else { return "-" }
                let sorted = values.sorted()
                return String(format: "%.1f/%.1f/%.1f", sorted[sorted.count / 2], sorted[sorted.count * 95 / 100], sorted[sorted.count - 1])
            }
            let lateCount = frameMilliseconds.filter { length in length > 25 }.count
            return "frame=\(spread(frameMilliseconds)) main_cpu=\(spread(workMilliseconds)) late=\(lateCount)/\(frameMilliseconds.count)"
        }
    }

    private let frames: Int
    private let step: @MainActor (Int) -> Void
    private var result = Result()
    private var frameNumber = 0
    private var previousFrame: CFTimeInterval = 0
    private var previousProcessor = 0.0
    private var continuation: CheckedContinuation<Void, Never>?

    private init(frames: Int, step: @escaping @MainActor (Int) -> Void) {
        self.frames = frames
        self.step = step
    }

    static func run(frames: Int, step: @escaping @MainActor (Int) -> Void) async -> Result {
        let work = SteadyFrameWork(frames: frames, step: step)
        let displayLink = CADisplayLink(target: work, selector: #selector(frameArrived))
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        displayLink.add(to: .main, forMode: .common)
        await withCheckedContinuation { continuation in work.continuation = continuation }
        displayLink.invalidate()
        return work.result
    }

    @objc private func frameArrived(_ displayLink: CADisplayLink) {
        guard let continuation else { return }
        let now = CACurrentMediaTime(), processor = ProcessResourceUsage.mainThreadProcessorSeconds()
        if frameNumber > 0 {
            result.frameMilliseconds.append((now - previousFrame) * 1_000)
            result.workMilliseconds.append((processor - previousProcessor) * 1_000)
        }
        previousFrame = now
        previousProcessor = processor
        guard frameNumber < frames else { self.continuation = nil; continuation.resume(); return }
        step(frameNumber)
        frameNumber += 1
    }
}

/// Runs only when asked for: `TEST_RUNNER_GRAPHITE_BENCHMARKS=1`. Prints one `GRAPHITE-SNAPPINESS` line per interaction with the
/// median and the worst of its repetitions; numbers and how they were taken are in `Docs/Snappiness-iPhone-and-iPad-todo.md`.
@MainActor
final class SnappinessBenchmarkHostedTests: XCTestCase {
    private static let repetitions = 4
    private let watch = InteractionFrameWatch()

    private static let shortNote = "Course 0/Short note.md"
    private static let files: [(name: String, path: String)] = [
        ("long-note", OwnerShapedVault.longLecturePath), ("tables", "Samples/Tables.md"), ("pictures", "Samples/Pictures.md"),
        ("math", "Samples/Math.md"), ("diagrams", "Samples/Diagrams.md"), ("pdf-embed", "Samples/PDF embed.md"),
        ("base", "Samples/Lectures.base"), ("canvas", "Samples/Board.canvas"), ("pdf", "Samples/Slides.pdf"),
    ]

    /// Nothing is measured, and nothing checked, unless the run asks for benchmarks: they take minutes and need a quiet Mac.
    override func invokeTest() {
        guard ProcessInfo.processInfo.environment["GRAPHITE_BENCHMARKS"] == "1" else { return }
        super.invokeTest()
    }

    // MARK: Opening files

    func testOpeningFilesFromTheList() async throws {
        let (workspace, window) = try await openWindow()
        // Round after round over every kind, so no file comes back while its own view is still kept.
        var opened: [String: [InteractionFrameWatch.Measurement]] = [:], returned: [String: [InteractionFrameWatch.Measurement]] = [:]
        _ = await goBackToTheList(in: window)
        for _ in 0..<Self.repetitions {
            for file in Self.files {
                opened[file.name, default: []].append(await open(try VaultPath(file.path), in: workspace, window: window))
                returned[file.name, default: []].append(await goBackToTheList(in: window))
            }
        }
        for file in Self.files {
            Self.report("open-\(file.name)", opened[file.name] ?? [])
            if Self.isPhone { Self.report("back-from-\(file.name)", returned[file.name] ?? []) }
        }
        var short: [InteractionFrameWatch.Measurement] = []
        for noteNumber in 0..<Self.repetitions {
            short.append(await open(try VaultPath("Course 0/Short note \(noteNumber).md"), in: workspace, window: window))
            _ = await goBackToTheList(in: window)
        }
        Self.report("open-short-note-first-time", short)
    }

    // MARK: Tabs and view modes

    func testSwitchingTabsAndViewModes() async throws {
        let (workspace, window) = try await openWindow()
        _ = await open(try VaultPath(OwnerShapedVault.longLecturePath), in: workspace, window: window)
        let session = try XCTUnwrap(workspace.markdownSession)
        var switches: [String: [InteractionFrameWatch.Measurement]] = [:]
        for _ in 0..<Self.repetitions {
            for (name, mode) in [("to-reading", NoteViewMode.reading), ("reading-to-live-preview", .livePreview),
                                 ("to-source", .source), ("source-to-live-preview", .livePreview)] {
                switches[name, default: []].append(await watch.measure(until: []) { session.viewMode = mode })
            }
        }
        for (name, measurements) in switches.sorted(by: { leftSwitch, rightSwitch in leftSwitch.key < rightSwitch.key }) {
            Self.report("view-\(name)", measurements)
        }

        let longTab = workspace.layout.activeTab.id
        await workspace.open(try VaultPath(Self.shortNote), placement: .newTab)
        let shortTab = workspace.layout.activeTab.id
        _ = await watch.measure(until: []) {}
        var toLong: [InteractionFrameWatch.Measurement] = [], toShort: [InteractionFrameWatch.Measurement] = []
        for _ in 0..<Self.repetitions {
            toLong.append(await watch.measure(until: []) { workspace.activateTab(longTab) })
            toShort.append(await watch.measure(until: []) { workspace.activateTab(shortTab) })
        }
        Self.report("tab-to-long-note", toLong)
        Self.report("tab-to-short-note", toShort)
    }

    // MARK: Work that comes after an interaction

    /// The picture of a tab that `TabOverviewModel` takes once the tab has been shown for a moment, which holds the main
    /// thread while a finger may already scroll the note.
    func testTheTabPictureTakenAfterOpening() async throws {
        let (workspace, window) = try await openWindow()
        for file in Self.files {
            _ = await open(try VaultPath(file.path), in: workspace, window: window)
            let area = try XCTUnwrap(Self.documentArea(in: window), "The document area is in the window.")
            var pictures: [InteractionFrameWatch.Measurement] = []
            for _ in 0..<Self.repetitions {
                pictures.append(await watch.measure(until: []) { _ = TabThumbnails.thumbnail(of: area) })
            }
            Self.report("tab-picture-\(file.name)", pictures)
            _ = await goBackToTheList(in: window)
        }
    }

    private static func documentArea(in view: UIView) -> DocumentAreaView? {
        if let area = view as? DocumentAreaView { return area }
        for subview in view.subviews { if let area = documentArea(in: subview) { return area } }
        return nil
    }

    // MARK: Typing and scrolling

    /// Letters typed into the middle of the long note, one every fourth frame, as fast as a quick writer's.
    func testTypingInTheLongNote() async throws {
        let (workspace, window) = try await openWindow()
        for (name, mode) in [("live-preview", NoteViewMode.livePreview), ("source", .source)] {
            _ = await open(try VaultPath(OwnerShapedVault.longLecturePath), in: workspace, window: window)
            workspace.markdownSession?.viewMode = mode
            _ = await watch.measure(until: []) {}
            let editor = try XCTUnwrap(Self.editor(in: window, showing: workspace.markdownSession?.text), "The note's editor is shown.")
            editor.beginEditing()
            let middle = (editor.text as NSString).lineRange(for: NSRange(location: editor.textStorage.length / 2, length: 0))
            editor.selectedRange = NSRange(location: max(middle.upperBound - 1, 0), length: 0)
            editor.scrollRangeToVisible(editor.selectedRange)
            _ = await watch.measure(until: []) {}
            let typing = await SteadyFrameWork.run(frames: 240) { frame in
                guard frame.isMultiple(of: 4) else { return }
                let letter = ["a", "n", "d", " ", "t", "h", "e", "n", " "][frame / 4 % 9]
                // As the keyboard does: the editor is asked about each letter first.
                if editor.delegate?.textView?(editor, shouldChangeTextIn: editor.selectedRange, replacementText: letter) != false { editor.insertText(letter) }
            }
            Self.report(typing, scenario: "typing-\(name)")
        }
    }

    /// Each kind of note scrolled down and back at a quick flick's speed, 30 points a frame.
    func testScrollingNotes() async throws {
        let (workspace, window) = try await openWindow()
        for file in Self.files where file.name != "pdf-embed" && file.name != "base" && file.name != "canvas" {
            _ = await open(try VaultPath(file.path), in: workspace, window: window)
            for (name, mode) in file.name == "pdf" ? [("pages", NoteViewMode.reading)] : [("live-preview", .livePreview), ("reading", .reading)] {
                workspace.markdownSession?.viewMode = mode
                _ = await watch.measure(until: []) {}
                let area = try XCTUnwrap(Self.documentArea(in: window), "The document area is in the window.")
                let frame = area.convert(area.bounds, to: window)
                let scroller = try XCTUnwrap(Self.scroller(in: window, over: frame), "The document scrolls.")
                let top = scroller.contentOffset.y
                let scrolling = await SteadyFrameWork.run(frames: 300) { frameNumber in
                    let furthest = max(top, scroller.contentSize.height + scroller.adjustedContentInset.bottom - scroller.bounds.height)
                    let offset = CGFloat(frameNumber < 150 ? frameNumber : 300 - frameNumber) * 30
                    scroller.contentOffset.y = min(top + offset, furthest)
                }
                Self.report(scrolling, scenario: "scroll-\(file.name)-\(name)")
            }
            workspace.markdownSession?.viewMode = .livePreview
            _ = await goBackToTheList(in: window)
        }
    }

    /// The tallest scroll view on screen over the document area.
    private static func scroller(in window: UIWindow, over frame: CGRect) -> UIScrollView? {
        var found: [UIScrollView] = []
        func collect(in view: UIView) {
            guard !view.isHidden, view.alpha > 0.01 else { return }
            if let scrollView = view as? UIScrollView, scrollView.contentSize.height > scrollView.bounds.height + 1,
               frame.intersects(scrollView.convert(scrollView.bounds, to: window)) { found.append(scrollView) }
            view.subviews.forEach(collect)
        }
        collect(in: window)
        func shownArea(_ scrollView: UIScrollView) -> CGFloat {
            let shown = scrollView.convert(scrollView.bounds, to: window).intersection(frame)
            return shown.width * shown.height
        }
        return found.max { first, second in shownArea(first) < shownArea(second) }
    }

    private static func report(_ work: SteadyFrameWork.Result, scenario: String) {
        print("GRAPHITE-SNAPPINESS device=\(isPhone ? "iPhone" : "iPad") scenario=\(scenario) " + work.summary)
    }

    // MARK: Search and the sidebar

    func testSearchAndSidebarPanels() async throws {
        let (workspace, window) = try await openWindow()
        _ = await goBackToTheList(in: window)
        var searched: [InteractionFrameWatch.Measurement] = [], cleared: [InteractionFrameWatch.Measurement] = []
        for query in ["inverter", "delay", "logical effort", "stage", "lecture 12"] {
            searched.append(await watch.measure(until: [.init(name: "shown") { !workspace.searchResults.isEmpty }]) { workspace.searchQuery = query })
            cleared.append(await watch.measure(until: []) { workspace.searchQuery = "" })
        }
        Self.report("search", searched)
        Self.report("search-cleared", cleared)
        for panel in [SidebarPanel.tags, .properties, .bookmarks, .calendar] {
            var shown: [InteractionFrameWatch.Measurement] = [], left: [InteractionFrameWatch.Measurement] = []
            for _ in 0..<Self.repetitions {
                shown.append(await watch.measure(until: []) { workspace.deviceDefaults.set(panel.rawValue, forKey: SidebarPanelSettingKey.panel) })
                left.append(await watch.measure(until: []) { workspace.deviceDefaults.set(SidebarPanel.files.rawValue, forKey: SidebarPanelSettingKey.panel) })
            }
            Self.report("panel-\(panel.rawValue)", shown)
            Self.report("panel-files-from-\(panel.rawValue)", left)
        }
        var toLibrary: [InteractionFrameWatch.Measurement] = [], toList: [InteractionFrameWatch.Measurement] = []
        for _ in 0..<Self.repetitions {
            toLibrary.append(await watch.measure(until: []) { workspace.preferences.library.presentation = .library })
            toList.append(await watch.measure(until: []) { workspace.preferences.library.presentation = .list })
        }
        Self.report("library", toLibrary)
        Self.report("list-from-library", toList)
    }

    // MARK: The window

    private static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private func openWindow() async throws -> (WorkspaceModel, UIWindow) {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "Snappiness", for: self).root
        _ = try OwnerShapedVault(noteCount: 1_400, pictureCount: 3_000, subjectCount: 300).write(into: vault)
        try SnappinessSamples.write(into: vault)
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault's index is built", timeoutSeconds: 120) { workspace.hasCompletedIndexScan && !workspace.isIndexing }
        let controller = UIHostingController(rootView: GraphiteRootView(workspace: workspace))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        addTeardownBlock { @MainActor in
            window.isHidden = true
            window.rootViewController = nil
        }
        // A note is opened from its folder's rows, so the folder is open, and the list scrolls to the note's row.
        workspace.expandedFolders.insert(try VaultPath(Self.shortNote).parent)
        await workspace.open(try VaultPath(Self.shortNote))
        workspace.markdownSession?.viewMode = .livePreview
        _ = await watch.measure(until: []) {}
        return (workspace, window)
    }

    /// Opens a file as a tap on its row does and watches until it is loaded and, for a note, until its text is on screen
    /// (`visible`) and has stopped moving (`in-place`).
    private func open(_ path: VaultPath, in workspace: WorkspaceModel, window: UIWindow) async -> InteractionFrameWatch.Measurement {
        var milestones: [InteractionFrameWatch.Milestone] = [.init(name: "loaded") { workspace.selection == path }]
        if DocumentKind(path: path) == .markdown {
            var steadyFrames = 0, previousLeft = CGFloat.infinity
            func left() -> CGFloat? {
                guard workspace.selection == path, let editor = Self.editor(in: window, showing: workspace.markdownSession?.text) else { return nil }
                let editorLayer = editor.layer.presentation() ?? editor.layer
                return editorLayer.convert(CGPoint.zero, to: window.layer.presentation() ?? window.layer).x
            }
            milestones.append(.init(name: "visible") { left().map { position in position < window.bounds.width - 4 } ?? false })
            milestones.append(.init(name: "in-place") {
                guard let position = left() else { return false }
                steadyFrames = abs(position - previousLeft) < 0.5 ? steadyFrames + 1 : 0
                previousLeft = position
                return steadyFrames >= 3
            })
        }
        return await watch.measure(until: milestones) { Task { await workspace.open(path) } }
    }

    /// The editor showing `text` in the window; found once a frame until it is there.
    private static func editor(in window: UIWindow, showing text: String?) -> MarkdownTextView? {
        guard let text else { return nil }
        let length = (text as NSString).length
        func find(in view: UIView) -> MarkdownTextView? {
            if let editor = view as? MarkdownTextView { return editor.textStorage.length == length ? editor : nil }
            for subview in view.subviews { if let found = find(in: subview) { return found } }
            return nil
        }
        return find(in: window)
    }

    /// Goes back to a phone's file list with the note bar's Home, once the slide that brought the note has ended; the
    /// iPad shows the list beside the note.
    private func goBackToTheList(in window: UIWindow) async -> InteractionFrameWatch.Measurement {
        guard Self.isPhone else { return .init() }
        await slideHasEnded(in: window)
        guard let goHome = homeAction(in: window) else { XCTFail("The note's column has its way Home."); return .init() }
        let measurement = await watch.measure(until: []) { goHome() }
        await slideHasEnded(in: window)
        return measurement
    }

    /// What the note bar's Home does, read from the column's edge swipe, which has the same action: finding the button itself
    /// needs the accessibility runtime, whose own work would be in the numbers.
    private func homeAction(in window: UIWindow) -> (() -> Void)? {
        func anchor(in view: UIView) -> PhoneBackSwipeAnchorView? {
            (view as? PhoneBackSwipeAnchorView) ?? view.subviews.lazy.map(anchor).first { found in found != nil } ?? nil
        }
        guard let anchor = anchor(in: window) else { return nil }
        return Mirror(reflecting: anchor).children.first { child in child.label == "goHome" }?.value as? () -> Void
    }

    /// A slide in or out that is still ending is cut short by the next one, which a person's tap rarely does.
    private func slideHasEnded(in window: UIWindow) async {
        try? await waitUntil("the slide has ended", timeoutSeconds: 4) { Self.stack(in: window.rootViewController)?.transitionCoordinator == nil }
    }

    private static func stack(in controller: UIViewController?) -> UINavigationController? {
        guard let controller else { return nil }
        if let navigation = controller as? UINavigationController, navigation.parent is UISplitViewController { return navigation }
        return controller.children.lazy.map(stack).first { found in found != nil } ?? nil
    }

    // MARK: Reporting

    private static func report(_ scenario: String, _ measurements: [InteractionFrameWatch.Measurement]) {
        func summary(_ values: [Double]) -> String {
            guard !values.isEmpty else { return "-" }
            let sorted = values.sorted()
            return String(format: "%.0f/%.0f", sorted[sorted.count / 2], sorted[sorted.count - 1])
        }
        let names = Set(measurements.flatMap(\.milestones.keys)).sorted()
        let milestones = names.map { name in
            "\(name)=\(summary(measurements.compactMap { measurement in measurement.milestones[name] }))"
        }.joined(separator: " ")
        print("GRAPHITE-SNAPPINESS device=\(isPhone ? "iPhone" : "iPad") scenario=\(scenario) \(milestones) settled=\(summary(measurements.map(\.settled))) "
              + "longest=\(summary(measurements.map(\.longestFrame))) late=\(summary(measurements.map { measurement in Double(measurement.lateFrames) })) "
              + "main_cpu=\(summary(measurements.map(\.mainThreadProcessor)))")
    }
}

/// The benchmark's own files, one of each kind a person opens. Nothing in them comes from a real note.
@MainActor
private enum SnappinessSamples {
    static func write(into vault: URL) throws {
        let folder = vault.appendingPathComponent("Samples", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let paragraph = "The delay of a chain of inverters is least when every stage bears the same effort, as [[Lecture 3]] derives."
        func save(_ text: String, _ path: String) throws { try Data(text.utf8).write(to: vault.appendingPathComponent(path)) }
        try save("# Short note\n\n\(paragraph)\n\n- one\n- two\n", "Course 0/Short note.md")
        for number in 0..<5 { try save("# Short note \(number)\n\n\(paragraph) Variant \(number).\n\n- [ ] a task\n", "Course 0/Short note \(number).md") }
        try save((1...12).map { table in
            "## Table \(table)\n\n| Stage | Size | Delay | Energy |\n| --- | --- | --- | --- |\n"
                + (1...12).map { row in "| \(row) | \(row * table) | \(row * 5) ps | **\(row)** fJ |" }.joined(separator: "\n")
        }.joined(separator: "\n\n"), "Samples/Tables.md")
        for picture in 0..<8 {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let size = CGSize(width: 3_000, height: 2_000)
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                for band in 0..<40 {
                    UIColor(hue: CGFloat((band + picture * 5) % 40) / 40, saturation: 0.6, brightness: 0.9, alpha: 1).setFill()
                    context.fill(CGRect(x: 0, y: CGFloat(band) * 50, width: size.width, height: 50))
                }
            }
            try image.jpegData(compressionQuality: 0.85)?.write(to: folder.appendingPathComponent("Photo \(picture).jpg"))
        }
        try save((0..<8).map { picture in "## Photo \(picture)\n\n\(paragraph)\n\n![[Photo \(picture).jpg]]" }.joined(separator: "\n\n"), "Samples/Pictures.md")
        try save((1...30).map { formula in
            "Formula \(formula) with $C_L$ and $R_{eq}$:\n\n$$\n"
                + "t_p = \\int_0^{\(formula)} \\frac{0.69\\, R_{eq}}{\\sqrt{x + \(formula)}} \\left( C_{int} + C_L \\right) dx\n$$"
        }.joined(separator: "\n\n"), "Samples/Math.md")
        try save((1...8).map { diagram in
            "## Diagram \(diagram)\n\n```mermaid\nflowchart TD\n  A\(diagram)[Start] --> B{Choice}\n"
                + "  B -->|yes| C[Size the stage]\n  B -->|no| D[Keep it]\n  C --> E[Measure]\n  D --> E\n```"
        }.joined(separator: "\n\n"), "Samples/Diagrams.md")
        _ = try PerformanceBenchmarkTests.makeLecturePDF(at: folder.appendingPathComponent("Slides.pdf"), pageCount: 60)
        try save("# Slides\n\n\(paragraph)\n\n![[Slides.pdf]]\n", "Samples/PDF embed.md")
        try save("filters:\n  and:\n    - file.ext == \"md\"\n"
            + "views:\n  - type: table\n    name: Lectures\n    order:\n      - file.name\n      - file.tags\n      - file.mtime\n", "Samples/Lectures.base")
        let nodes = (0..<40).map { node in
            "{\"id\":\"n\(node)\",\"type\":\"text\",\"text\":\"## Card \(node)\\n\\nA card with **text**.\","
                + "\"x\":\((node % 8) * 300),\"y\":\((node / 8) * 220),\"width\":260,\"height\":180}"
        }
        let edges = (0..<39).map { edge in
            "{\"id\":\"e\(edge)\",\"fromNode\":\"n\(edge)\",\"fromSide\":\"right\",\"toNode\":\"n\(edge + 1)\",\"toSide\":\"left\"}"
        }
        try save("{\"nodes\":[\(nodes.joined(separator: ","))],\"edges\":[\(edges.joined(separator: ","))]}", "Samples/Board.canvas")
    }
}
#endif
