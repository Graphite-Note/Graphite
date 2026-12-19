/**
 * File: PerformanceBenchmarkTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Time, processor and memory use of opening, scrolling and typing in a long note (in a paragraph, a
 *              list item and a callout), of scrolling a note of handwritten PDFs, of switching between open tabs, of
 *              opening and scrolling a long PDF with its pages sidebar, of an embedded PDF while other files change,
 *              and of the map's updates; callouts of several blocks against callouts of one, scrolled as a finger does;
 *              the long note scrolled by trackpad gestures on the Mac, with Control held and after a resize.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.16
 * Date: 19/12/2026
 */
import XCTest
import SwiftUI
import PDFKit
import CoreText
@testable import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Time, processor and memory use of opening, scrolling and typing in a long note (in a
/// paragraph, a list item and a callout), of scrolling a note of handwritten PDFs, of
/// switching between open tabs, of opening and scrolling a long PDF with its pages sidebar,
/// of an embedded PDF while other files change, and of the map's updates. The same file
/// runs on the Mac (`swift test`) and in the hosted iPad tests, so both platforms are
/// measured the same way.
///
/// The benchmarks run only when asked for, as they take minutes:
/// `GRAPHITE_BENCHMARKS=1 swift test -c release -Xswiftc -enable-testing --filter PerformanceBenchmarkTests`
/// on the Mac, and `TEST_RUNNER_GRAPHITE_BENCHMARKS=1 xcodebuild test … -only-testing:GraphiteIntegrationTests/PerformanceBenchmarkTests`
/// for the iPad. Each prints one `GRAPHITE-BENCH` line per run.
///
/// A frame's cost is the main thread's work for one scroll step or keystroke: the step
/// itself, plus how late a 16 ms timer then fires, which is the time the main thread spent
/// on what the step set off (SwiftUI updates, layout, drawing).
@MainActor
final class PerformanceBenchmarkTests: XCTestCase {
    private static let runCount = 3
    nonisolated private static let frameInterval = Duration.milliseconds(16)
    #if canImport(UIKit)
    /// The iPhone runs the same benchmarks in a window of its own screen's size; the simulator names it.
    nonisolated private static let platformName =
        ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]?.hasPrefix("iPhone") == true ? "iPhone" : "iPad"
    #else
    nonisolated private static let platformName = "Mac"
    #endif
    /// The iPad Pro 11-inch's portrait window, used on the Mac too; an iPhone takes its screen.
    private static let windowSize = CGSize(width: 834, height: 1210)

    private var temporaryDirectories: [URL] = []
    #if canImport(UIKit)
    private var windows: [UIWindow] = []
    #else
    private var windows: [NSWindow] = []
    #endif

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["GRAPHITE_BENCHMARKS"] == "1",
                          "Benchmarks run only with GRAPHITE_BENCHMARKS=1.")
        #if os(macOS)
        // As the app does before its first window.
        MacViewDrawing.drawLargeViewsWithoutTheMetalRenderer()
        #endif
    }

    override func tearDown() async throws {
        for window in windows { close(window) }
        windows.removeAll()
        for directory in temporaryDirectories { try? FileManager.default.removeItem(at: directory) }
        temporaryDirectories.removeAll()
    }

    // MARK: A long note

    func testOpeningScrollingAndTypingInALongNote() async throws {
        let noteText = Self.longLectureNote(sectionCount: 40)
        for run in 1...Self.runCount {
            let vault = try makeTemporaryDirectory(named: "NoteBenchmark")
            let notePath = try VaultPath("Lecture.md")
            try Data(noteText.utf8).write(to: vault.appendingPathComponent(notePath.rawValue))
            let workspace = WorkspaceModel()
            workspace.folderAccess = FolderAccess(root: vault)
            workspace.store = VaultStore(root: vault)
            let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
            workspace.index = index
            _ = try await index.reconcile(root: vault)

            let footprintBeforeOpening = ProcessResourceUsage.memoryFootprintBytes()
            // Opening: from the request to a laid-out editor with its first blocks drawn.
            let opening = BenchmarkMeasurement(scenario: "note-open", run: run)
            await workspace.open(notePath, placement: .currentTab)
            let tab = try XCTUnwrap(workspace.layout.tabID(showing: notePath))
            let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
            session.viewMode = .livePreview
            let window = try host(NavigationStack {
                WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            })
            let editor = try await waitForValue(timeout: .seconds(20)) { () -> BenchmarkTextView? in
                self.layOut(window)
                guard let editor = self.descendants(of: self.contentView(of: window), matching: BenchmarkTextView.self).first,
                      self.text(of: editor) == session.text, self.visibleBounds(of: editor).width > 0,
                      !self.blockViews(in: editor).isEmpty else { return nil }
                return editor
            }
            opening.finish()

            // Scrolling to the end and back, a step of 40% of the window at a time.
            let scrolling = BenchmarkMeasurement(scenario: "note-scroll", run: run)
            let jumps = ScrollJumpRecord(scenario: "note-scroll-jumps", run: run)
            for direction in [1.0, -1.0] {
                // Each way on its own too: down, blocks are drawn the first time; up, again.
                let way = BenchmarkMeasurement(scenario: direction > 0 ? "note-scroll-down" : "note-scroll-up", run: run)
                let wayJumps = ScrollJumpRecord(scenario: direction > 0 ? "note-scroll-jumps-down" : "note-scroll-jumps-up", run: run)
                defer { way.finish(); wayJumps.finish() }
                var stepCount = 0
                while stepCount < 2_000 {
                    let viewportHeight = visibleBounds(of: editor).height
                    let currentOffset = scrollOffset(of: editor)
                    let lastOffset = max(0, documentHeight(of: editor) - viewportHeight)
                    let nextOffset = min(lastOffset, max(0, currentOffset + direction * viewportHeight * 0.4))
                    if abs(nextOffset - currentOffset) < 1 { break }
                    let anchor = scrollAnchor(in: editor)
                    await scrolling.measureFrame { self.scroll(editor, to: nextOffset) }
                    way.recordFrame(from: scrolling)
                    if let anchor {
                        let screenPositionAfter = screenPosition(of: anchor.location, in: editor)
                        for record in [jumps, wayJumps] { record.record(anchor, movedTo: screenPositionAfter, scrolledBy: nextOffset - currentOffset) }
                    }
                    stepCount += 1
                }
            }
            scrolling.finish()
            jumps.finish()

            // Typing forty characters in the middle of the note.
            let middle = (text(of: editor) as NSString).range(of: "## Section 20").location
            scroll(editor, to: max(0, (documentHeight(of: editor) - visibleBounds(of: editor).height) / 2))
            select(NSRange(location: middle, length: 0), in: editor)
            let typing = BenchmarkMeasurement(scenario: "note-typing", run: run)
            for character in "The inverter's delay grows with its load" {
                await typing.measureFrame { self.type(String(character), in: editor) }
            }
            typing.finish()
            // Typing at the end of a list item and in a callout's body, with the keyboard focus a
            // person typing gives the note, so the callout shows its source as it is edited.
            focus(editor)
            let listLine = (text(of: editor) as NSString).range(of: "- Keep the stage effort near four")
            select(NSRange(location: NSMaxRange(listLine), length: 0), in: editor)
            let listTyping = BenchmarkMeasurement(scenario: "note-typing-list", run: run)
            for character in " and check the load" {
                await listTyping.measureFrame { self.type(String(character), in: editor) }
            }
            listTyping.finish()
            let quoteLine = (text(of: editor) as NSString).range(of: "> A fanout of four gives a delay close to the optimum, whatever the technology.")
            select(NSRange(location: NSMaxRange(quoteLine), length: 0), in: editor)
            let quoteTyping = BenchmarkMeasurement(scenario: "note-typing-callout", run: run)
            for character in " Check it again" {
                await quoteTyping.measureFrame { self.type(String(character), in: editor) }
            }
            quoteTyping.finish()
            try? await workspace.document(for: tab).saveAllChanges()
            close(window, of: workspace)
            try await reportMemoryKept(scenario: "note-memory-kept-after-close", run: run, since: footprintBeforeOpening)
        }
    }

    /// Reading a long note: a step of 80 % of the window at a time, with a pause of 0.8 s after
    /// each, as a person reads a screen and then scrolls on. The first time down, so every block's
    /// view is new; the pauses are not measured, only the steps.
    func testReadingALongNoteAScreenAtATime() async throws {
        let noteText = Self.longLectureNote(sectionCount: 40)
        for run in 1...Self.runCount {
            let vault = try makeTemporaryDirectory(named: "ReadingBenchmark")
            let notePath = try VaultPath("Lecture.md")
            try Data(noteText.utf8).write(to: vault.appendingPathComponent(notePath.rawValue))
            let workspace = WorkspaceModel()
            workspace.folderAccess = FolderAccess(root: vault)
            workspace.store = VaultStore(root: vault)
            let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
            workspace.index = index
            _ = try await index.reconcile(root: vault)
            await workspace.open(notePath, placement: .currentTab)
            let tab = try XCTUnwrap(workspace.layout.tabID(showing: notePath))
            let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
            session.viewMode = .livePreview
            let window = try host(NavigationStack {
                WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            })
            let editor = try await waitForValue(timeout: .seconds(20)) { () -> BenchmarkTextView? in
                self.layOut(window)
                guard let editor = self.descendants(of: self.contentView(of: window), matching: BenchmarkTextView.self).first,
                      self.text(of: editor) == session.text, self.visibleBounds(of: editor).width > 0,
                      !self.blockViews(in: editor).isEmpty else { return nil }
                return editor
            }
            let reading = BenchmarkMeasurement(scenario: "note-reading-down", run: run)
            for _ in 0..<24 {
                // A person reading the screen; the editor's own waits run meanwhile.
                let pauseEnd = ContinuousClock.now + .milliseconds(800)
                _ = try await waitForValue(timeout: .seconds(5)) { ContinuousClock.now >= pauseEnd ? true : nil }
                let viewportHeight = visibleBounds(of: editor).height
                let currentOffset = scrollOffset(of: editor)
                let nextOffset = min(max(0, documentHeight(of: editor) - viewportHeight), currentOffset + viewportHeight * 0.8)
                if abs(nextOffset - currentOffset) < 1 { break }
                await reading.measureFrame { self.scroll(editor, to: nextOffset) }
            }
            reading.finish()
            close(window, of: workspace)
        }
    }

    /// Scrolling a long note as a finger or a trackpad does: a little every frame (32 points,
    /// about 2,000 points a second), down to the end and back up, then still for a second.
    /// Every frame, lines at a sixth, a half and five sixths of the screen are followed, so text
    /// that moves by more than the scroll, anywhere on the screen and at any moment, counts: a
    /// block's height that arrives a few frames after its view, or after the scroll stopped.
    func testScrollingALongNoteAsAFingerDoes() async throws {
        let noteText = Self.longLectureNote(sectionCount: 40)
        for run in 1...Self.runCount {
            let (workspace, window, editor) = try await openInLivePreview(noteText, directoryName: "FingerScrollBenchmark")
            for direction in [1.0, -1.0] {
                let name = direction > 0 ? "down" : "up"
                let scrolling = BenchmarkMeasurement(scenario: "note-finger-scroll-\(name)", run: run)
                let jumps = ScrollJumpRecord(scenario: "note-finger-jumps-\(name)", run: run)
                let stillJumps = ScrollJumpRecord(scenario: "note-finger-jumps-still-after-\(name)", run: run)
                // The frames after the scroll stops, measured apart so they leave the scroll's frames as they are.
                let still = BenchmarkMeasurement(scenario: "note-finger-still-after-\(name)", run: run)
                var frame = 0
                while frame < 5_000 {
                    let viewportHeight = visibleBounds(of: editor).height
                    let currentOffset = scrollOffset(of: editor)
                    let nextOffset = min(max(0, documentHeight(of: editor) - viewportHeight), max(0, currentOffset + direction * 32))
                    if abs(nextOffset - currentOffset) < 1 { break }
                    let anchors = screenAnchors(in: editor)
                    await scrolling.measureFrame { self.scroll(editor, to: nextOffset) }
                    recordLargestMove(of: anchors, scrolledBy: nextOffset - currentOffset, in: editor, to: jumps, frame: frame, run: run, way: name)
                    frame += 1
                }
                for stillFrame in 0..<60 {
                    let anchors = screenAnchors(in: editor)
                    await still.measureFrame {}
                    recordLargestMove(of: anchors, scrolledBy: 0, in: editor, to: stillJumps, frame: stillFrame, run: run, way: "still-after-\(name)")
                }
                scrolling.finish()
                still.finish()
                jumps.finish()
                stillJumps.finish()
            }
            close(window, of: workspace)
        }
    }

    /// Callouts of several blocks against callouts of one: the long note scrolled down as a finger
    /// does (32 points a frame, the first time, so every block's view is new), once with each
    /// callout a paragraph and once with a paragraph and a list of two items, which Textual lays
    /// out as a stack of blocks. The two notes take turns, in both orders, so a load on the
    /// machine weighs on both alike; the difference between them is the cost of the stack.
    func testScrollingCalloutsOfSeveralBlocksAsAFingerDoes() async throws {
        let notes = [("callout-paragraph", Self.longLectureNote(sectionCount: 40)),
                     ("callout-paragraph-and-list", Self.longLectureNote(sectionCount: 40, calloutsHoldAList: true))]
        for run in 1...(Self.runCount + 1) {
            for (name, noteText) in run.isMultiple(of: 2) ? notes.reversed() : notes {
                let (workspace, window, editor) = try await openInLivePreview(noteText, directoryName: "CalloutScrollBenchmark")
                let scrolling = BenchmarkMeasurement(scenario: "note-finger-scroll-down-\(name)", run: run)
                let jumps = ScrollJumpRecord(scenario: "note-finger-jumps-down-\(name)", run: run)
                var frame = 0
                while frame < 5_000 {
                    let viewportHeight = visibleBounds(of: editor).height
                    let currentOffset = scrollOffset(of: editor)
                    let nextOffset = min(max(0, documentHeight(of: editor) - viewportHeight), currentOffset + 32)
                    if abs(nextOffset - currentOffset) < 1 { break }
                    let anchors = screenAnchors(in: editor)
                    await scrolling.measureFrame { self.scroll(editor, to: nextOffset) }
                    recordLargestMove(of: anchors, scrolledBy: nextOffset - currentOffset, in: editor, to: jumps, frame: frame, run: run, way: name)
                    frame += 1
                }
                scrolling.finish()
                jumps.finish()
                close(window, of: workspace)
            }
        }
    }

    /// A vault of the one note `noteText`, opened in Live Preview in a window of its own, once its
    /// editor shows the note and its first blocks.
    private func openInLivePreview(_ noteText: String, directoryName: String) async throws -> (WorkspaceModel, BenchmarkWindow, BenchmarkTextView) {
        let vault = try makeTemporaryDirectory(named: directoryName)
        let notePath = try VaultPath("Lecture.md")
        try Data(noteText.utf8).write(to: vault.appendingPathComponent(notePath.rawValue))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
        workspace.index = index
        _ = try await index.reconcile(root: vault)
        await workspace.open(notePath, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: notePath))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        let window = try host(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        let editor = try await waitForValue(timeout: .seconds(20)) { () -> BenchmarkTextView? in
            self.layOut(window)
            guard let editor = self.descendants(of: self.contentView(of: window), matching: BenchmarkTextView.self).first,
                  self.text(of: editor) == session.text, self.visibleBounds(of: editor).width > 0,
                  !self.blockViews(in: editor).isEmpty else { return nil }
            return editor
        }
        return (workspace, window, editor)
    }

    /// Lines at a sixth, a half and five sixths of the screen, and where they show.
    private func screenAnchors(in editor: BenchmarkTextView) -> [ScrollAnchor] {
        guard let textLayoutManager = editor.textLayoutManager else { return [] }
        return [1.0 / 6, 0.5, 5.0 / 6].compactMap { fraction in
            let y = scrollOffset(of: editor) + visibleBounds(of: editor).height * fraction - textContainerTop(of: editor)
            guard let fragment = textLayoutManager.textLayoutFragment(for: CGPoint(x: 1, y: y)) else { return nil }
            let location = fragment.rangeInElement.location
            return screenPosition(of: location, in: editor).map { position in ScrollAnchor(location: location, screenPosition: position) }
        }
    }

    private func recordLargestMove(of anchors: [ScrollAnchor], scrolledBy distance: CGFloat, in editor: BenchmarkTextView,
                                   to record: ScrollJumpRecord, frame: Int, run: Int, way: String) {
        let moves = anchors.map { anchor in
            screenPosition(of: anchor.location, in: editor).map { position in position - (anchor.screenPosition - distance) } ?? 0
        }
        guard let largest = moves.max(by: { first, second in abs(first) < abs(second) }) else { return }
        record.record(jump: abs(largest))
        guard abs(largest) > 2, let textLayoutManager = editor.textLayoutManager,
              let contentManager = textLayoutManager.textContentManager else { return }
        let source = text(of: editor) as NSString
        let described = zip(anchors, moves).map { anchor, move in
            let offset = contentManager.offset(from: contentManager.documentRange.location, to: anchor.location)
            let line = source.substring(with: source.lineRange(for: NSRange(location: min(offset, source.length), length: 0)))
            return String(format: "%.1f@%.0f'%@'", move, anchor.screenPosition, String(line.prefix(40)).replacingOccurrences(of: "\n", with: ""))
        }
        print("GRAPHITE-JUMP run=\(run) way=\(way) frame=\(frame) offset=\(Int(scrollOffset(of: editor))) moves=\(described.joined(separator: " | "))")
    }

    #if os(macOS)
    /// The long note scrolled on the Mac as a trackpad scrolls it: gestures of scroll events
    /// with their phases (began, changed, ended) and their momentum, put in the
    /// application's event queue, from which AppKit's responsive scrolling takes them as it takes
    /// a trackpad's, down to the end and back to the top. Every gesture is timed and three lines
    /// are followed across it, as in `testScrollingALongNoteAsAFingerDoes`. Then, as a person would check
    /// by hand: a gesture with Control held scrolls the note and leaves its text size alone
    /// (the Mac changes the size with ⌘+, ⌘– and ⌘0 only, since 2026-12-12); every gesture
    /// reaches the text view's own `scrollWheel(with:)`, which closes a link's card; and a
    /// gesture right after the window narrows or widens stays where it scrolled to once the
    /// width settles, instead of snapping back to the line held through the resize.
    func testScrollingALongNoteWithTrackpadGesturesOnTheMac() async throws {
        let noteText = Self.longLectureNote(sectionCount: 40)
        for run in 1...Self.runCount {
            let (workspace, window, editor) = try await openInLivePreview(noteText, directoryName: "TrackpadScrollBenchmark")
            // On screen for AppKit, which routes a window's scroll events only then, without showing on the developer's screen.
            window.showInvisibly()
            layOut(window)
            let gesturesSeen = GestureCount()
            let releaseHeldLine = editor.didScrollByWheel
            editor.didScrollByWheel = {
                gesturesSeen.count += 1
                releaseHeldLine?()
            }
            // A trackpad's sign depends on the scrolling direction set for the device: the first gesture, sent at the top, finds it.
            var towardTheEnd: Int32 = -40
            try await sendTrackpadGesture(towardTheEnd, through: window, to: editor)
            if scrollOffset(of: editor) < 1 { towardTheEnd = 40 }
            for (name, delta) in [("down", towardTheEnd), ("up", -towardTheEnd)] {
                let scrolling = BenchmarkMeasurement(scenario: "note-trackpad-gestures-\(name)", run: run)
                let jumps = ScrollJumpRecord(scenario: "note-trackpad-jumps-\(name)", run: run)
                var gesture = 0
                var gesturesThatDidNotMove: [Int] = []
                while gesture < 400 {
                    let offsetBefore = scrollOffset(of: editor)
                    let end = max(0, documentHeight(of: editor) - visibleBounds(of: editor).height)
                    if name == "down" ? offsetBefore >= end - 1 : offsetBefore < 1 { break }
                    try await sendTrackpadGesture(delta, through: window, to: editor, measuring: scrolling, jumps: jumps, run: run, way: name)
                    if abs(scrollOffset(of: editor) - offsetBefore) < 1 {
                        gesturesThatDidNotMove.append(Int(offsetBefore))
                        if gesturesThatDidNotMove.count > 20 { break }
                    }
                    gesture += 1
                }
                scrolling.finish()
                jumps.finish()
                print("GRAPHITE-CHECK platform=Mac scenario=trackpad-gestures-\(name) run=\(run) gestures=\(gesture) did_not_move_at=\(gesturesThatDidNotMove)")
                XCTAssertTrue(gesturesThatDidNotMove.isEmpty, "Every gesture scrolls the note (\(name)): \(gesturesThatDidNotMove).")
            }
            XCTAssertLessThan(scrollOffset(of: editor), 1, "The gestures bring the note back to its top.")
            let gesturesSentSoFar = gesturesSeen.count
            XCTAssertGreaterThan(gesturesSentSoFar, 2, "Every gesture reaches the text view's own scrollWheel(with:).")

            let bodyLocation = (text(of: editor) as NSString).range(of: "of an inverter driving a load").location
            let sizeBefore = try XCTUnwrap(fontSize(at: bodyLocation, in: editor))
            try await sendTrackpadGesture(towardTheEnd, modifiers: .maskControl, through: window, to: editor)
            let sizeAfter = try XCTUnwrap(fontSize(at: bodyLocation, in: editor))
            XCTAssertEqual(sizeAfter, sizeBefore, "Control-scrolling leaves the text size alone.")
            XCTAssertGreaterThan(scrollOffset(of: editor), 100, "Control-scrolling scrolls the note.")

            for (name, widthChange) in [("narrower", -320.0), ("wider", 320.0)] {
                for _ in 0..<6 { try await sendTrackpadGesture(towardTheEnd, through: window, to: editor) }
                window.setContentSize(CGSize(width: window.contentLayoutRect.width + widthChange, height: window.contentLayoutRect.height))
                layOut(window)
                try await sendTrackpadGesture(towardTheEnd, through: window, to: editor)
                // The lines on screen once the gesture stops, and where they are once the width has settled: a snap back
                // moves them; TextKit measuring the text above again changes the scroll offset and leaves them where they are.
                let anchors = screenAnchors(in: editor)
                let scrolledTo = scrollOffset(of: editor)
                // A snap back came 350 ms after the width settled; a second without a move is past it.
                try await waitUntilStill(editor, in: window, for: .seconds(1), timeoutSeconds: 10)
                let moves = anchors.map { anchor in screenPosition(of: anchor.location, in: editor).map { position in position - anchor.screenPosition } ?? .infinity }
                let largestMove = moves.map(abs).max() ?? .infinity
                print("GRAPHITE-CHECK platform=Mac scenario=trackpad-after-\(name)-window run=\(run) scrolled_to=\(Int(scrolledTo)) settled_at=\(Int(scrollOffset(of: editor))) lines_moved_pt=\(moves.map { Int($0.rounded()) })")
                XCTAssertLessThan(largestMove, 2, "A gesture right after the window gets \(name) is not undone once the width settles.")
            }
            print("GRAPHITE-CHECK platform=Mac scenario=trackpad-gestures run=\(run) gestures_through_text_view=\(gesturesSeen.count) font_before=\(sizeBefore) font_after_control_scroll=\(sizeAfter)")
            close(window, of: workspace)
        }
    }

    /// Counts the gestures that reached the text view.
    private final class GestureCount {
        var count = 0
    }

    /// One trackpad gesture, as AppKit receives it: may begin, began, 11 changes of `delta`
    /// points, ended, then 30 momentum events slowing by 5 % each, stamped 16.7 ms apart up to
    /// now. They go into the application's event queue and are handed to the window as the
    /// application's loop hands them: once a gesture begins, AppKit's responsive scrolling takes
    /// the rest of the gesture from the queue itself and scrolls at the display's pace. (Events
    /// put in the queue one at a time from another thread do not work here: the tracking then
    /// waits for the window server's own events.) The gesture is over when the note has stood
    /// still for three frames. With `measuring`, the gesture is one measurement, and the lines
    /// on screen are followed across it.
    private func sendTrackpadGesture(_ delta: Int32, modifiers: CGEventFlags = [], through window: NSWindow, to editor: MarkdownMacTextView,
                                     measuring: BenchmarkMeasurement? = nil, jumps: ScrollJumpRecord? = nil, run: Int = 0, way: String = "") async throws {
        let visible = visibleBounds(of: editor)
        let middle = editor.convert(CGPoint(x: visible.midX, y: visible.midY), to: nil)
        var phases: [(delta: Int32, phase: Int64, momentum: Int64)] = [(0, 128, 0), (delta, 1, 0)]
        phases += Array(repeating: (delta, 2, 0), count: 11)
        phases.append((0, 4, 0))
        var momentum = Double(delta)
        for step in 0..<30 {
            momentum *= 0.95
            phases.append((Int32(momentum.rounded()), 0, step == 0 ? 1 : 2))
        }
        phases.append((0, 0, 3))
        let frameNanoseconds: UInt64 = 16_666_667
        let firstTimestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - UInt64(phases.count - 1) * frameNanoseconds
        let events = try phases.enumerated().map { index, step in
            let scrollEvent = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: step.delta, wheel2: 0, wheel3: 0))
            // The window sits at the screen's origin, so its points are the screen's (flipped for Core Graphics).
            scrollEvent.location = CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.height ?? 0) - middle.y)
            scrollEvent.timestamp = firstTimestamp + UInt64(index) * frameNanoseconds
            scrollEvent.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
            scrollEvent.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.windowNumber))
            scrollEvent.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            scrollEvent.setIntegerValueField(.scrollWheelEventScrollPhase, value: step.phase)
            scrollEvent.setIntegerValueField(.scrollWheelEventMomentumPhase, value: step.momentum)
            scrollEvent.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(step.delta))
            scrollEvent.flags = modifiers
            return try XCTUnwrap(NSEvent(cgEvent: scrollEvent))
        }
        let anchors = jumps == nil ? [] : screenAnchors(in: editor)
        let offsetBefore = scrollOffset(of: editor)
        let application = NSApplication.shared
        let gesture = {
            for event in events { application.postEvent(event, atStart: false) }
            while let event = application.nextEvent(matching: .scrollWheel, until: .distantPast, inMode: .default, dequeue: true) {
                window.sendEvent(event)
            }
            try await self.waitUntilStill(editor, in: window, for: Self.frameInterval * 3, timeoutSeconds: 5)
        }
        if let measuring { try await measuring.measureFrame(gesture) } else { try await gesture() }
        if let jumps {
            recordLargestMove(of: anchors, scrolledBy: scrollOffset(of: editor) - offsetBefore, in: editor, to: jumps,
                              frame: Int(offsetBefore), run: run, way: way)
        }
    }

    /// Lays the window out about once a display frame until the note has not scrolled for `still`.
    private func waitUntilStill(_ editor: MarkdownMacTextView, in window: NSWindow, for still: Duration, timeoutSeconds: TimeInterval) async throws {
        var lastOffset = scrollOffset(of: editor)
        var stillSince = ContinuousClock.now
        try await waitUntil("the note stands still", timeoutSeconds: timeoutSeconds, pollingIntervalSeconds: 1.0 / 60) {
            layOut(window)
            let offset = scrollOffset(of: editor)
            if abs(offset - lastOffset) >= 0.5 {
                lastOffset = offset
                stillSince = .now
            }
            return stillSince.duration(to: .now) >= still
        }
    }

    private func fontSize(at location: Int, in editor: MarkdownMacTextView) -> CGFloat? {
        guard let storage = editor.textStorage, location < storage.length else { return nil }
        return (storage.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.pointSize
    }
    #endif

    // MARK: A note of handwritten PDFs

    /// Scrolling down a homework note that embeds seven PDFs of five pages, each page written with 520 strokes, at about the
    /// speed of scrolling such a note on the Mac on 2026-11-15 (a step of 20 points every 16 ms), then back up. On the
    /// Mac every stroke is an annotation PDFKit draws in a layer of its own, so a PDF coming into view brings thousands of them.
    /// Every frame counts the main thread's work, including what the embeds set off after they appear.
    func testScrollingANoteOfHandwrittenPDFs() async throws {
        let pdfNames = (2...8).map { number in "Q\(number).pdf" }
        let noteText = "# Homework\n\nThe questions of this week, with the answers written on them.\n\n" + pdfNames.map { pdfName in
            "## \(pdfName.dropLast(4))\n\n> [!note]+ Reading for this question\n> - The chapter on refresh.\n> - Bank-level parallelism.\n\n![[\(pdfName)]]\n\n"
        }.joined()
        let letterPage = CGSize(width: 612, height: 792)
        for run in 1...2 {
            let vault = try makeTemporaryDirectory(named: "InkedEmbedsBenchmark")
            for pdfName in pdfNames {
                let location = vault.appendingPathComponent(pdfName)
                try DenseHandwritingNotebook.write(pageCount: 5, strokesPerPage: 520, to: location, pageSize: letterPage)
            }
            let notePath = try VaultPath("Homework.md")
            try Data(noteText.utf8).write(to: vault.appendingPathComponent(notePath.rawValue))
            let workspace = WorkspaceModel()
            workspace.folderAccess = FolderAccess(root: vault)
            workspace.store = VaultStore(root: vault)
            let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
            workspace.index = index
            _ = try await index.reconcile(root: vault)
            await workspace.open(notePath, placement: .currentTab)
            let tab = try XCTUnwrap(workspace.layout.tabID(showing: notePath))
            let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
            session.viewMode = .livePreview
            let window = try host(NavigationStack {
                WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            })
            #if os(macOS)
            window.showInvisibly()
            #endif
            let editor = try await waitForValue(timeout: .seconds(20)) { () -> BenchmarkTextView? in
                self.layOut(window)
                guard let editor = self.descendants(of: self.contentView(of: window), matching: BenchmarkTextView.self).first,
                      self.text(of: editor) == session.text, self.visibleBounds(of: editor).width > 0,
                      !self.blockViews(in: editor).isEmpty else { return nil }
                return editor
            }
            for direction in [1.0, -1.0] {
                // The note settles first, as when a person opens it and starts to read; the editor's own waits run meanwhile.
                let pauseEnd = ContinuousClock.now + .seconds(2)
                _ = try await waitForValue(timeout: .seconds(5)) { ContinuousClock.now >= pauseEnd ? true : nil }
                let scrolling = BenchmarkMeasurement(scenario: direction > 0 ? "inked-embeds-scroll-down" : "inked-embeds-scroll-up", run: run)
                var stepCount = 0
                while stepCount < 3_000 {
                    let currentOffset = scrollOffset(of: editor)
                    let lastOffset = max(0, documentHeight(of: editor) - visibleBounds(of: editor).height)
                    let nextOffset = min(lastOffset, max(0, currentOffset + direction * 20))
                    if abs(nextOffset - currentOffset) < 1 { break }
                    await scrolling.measureFrame { self.scroll(editor, to: nextOffset) }
                    stepCount += 1
                }
                scrolling.finish()
            }
            close(window, of: workspace)
        }
    }

    // MARK: Switching tabs

    /// Switching between open tabs, from the request to the tab's document laid out and shown
    /// (a note's editor with its rendered blocks, a PDF's visible pages), plus the main
    /// thread's work that follows. Three patterns: back and forth between two notes; round all
    /// five notes, more than the hidden editors kept (`MarkdownEditorRetention`); and between a
    /// note and a PDF.
    func testSwitchingBetweenOpenTabs() async throws {
        for run in 1...Self.runCount {
            let vault = try makeTemporaryDirectory(named: "TabSwitchBenchmark")
            let notePaths = try (1...5).map { noteNumber in try VaultPath("Lecture \(noteNumber).md") }
            for (noteIndex, path) in notePaths.enumerated() {
                let noteText = Self.longLectureNote(sectionCount: 20).replacingOccurrences(of: "Section ", with: "Part \(noteIndex + 1).")
                try Data(noteText.utf8).write(to: vault.appendingPathComponent(path.rawValue))
            }
            let pdfPath = try VaultPath("Handout.pdf")
            _ = try Self.makeLecturePDF(at: vault.appendingPathComponent(pdfPath.rawValue), pageCount: 40)
            let workspace = WorkspaceModel()
            workspace.folderAccess = FolderAccess(root: vault)
            workspace.store = VaultStore(root: vault)
            let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
            workspace.index = index
            _ = try await index.reconcile(root: vault)
            let window = try host(NavigationStack {
                WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
            })
            var noteTabs: [UUID] = []
            for (noteIndex, path) in notePaths.enumerated() {
                await workspace.open(path, placement: noteIndex == 0 ? .currentTab : .newTab)
                let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
                workspace.document(for: tab).markdownSession?.viewMode = .livePreview
                noteTabs.append(tab)
                try await waitUntilShown(tab, in: window, workspace: workspace)
            }
            await workspace.open(pdfPath, placement: .newTab)
            let pdfTab = try XCTUnwrap(workspace.layout.tabID(showing: pdfPath))
            try await waitUntilShown(pdfTab, in: window, workspace: workspace)
            // Every tab has been shown once, as after a while of work.

            let pair = BenchmarkMeasurement(scenario: "tab-switch-pair", run: run)
            for switchNumber in 0..<10 {
                try await measureSwitch(to: noteTabs[switchNumber % 2 == 0 ? 3 : 4], in: window, workspace: workspace, measurement: pair)
            }
            pair.finish()

            let round = BenchmarkMeasurement(scenario: "tab-switch-round", run: run)
            for switchNumber in 0..<10 {
                try await measureSwitch(to: noteTabs[switchNumber % noteTabs.count], in: window, workspace: workspace, measurement: round)
            }
            round.finish()

            let withPDF = BenchmarkMeasurement(scenario: "tab-switch-pdf", run: run)
            for switchNumber in 0..<6 {
                try await measureSwitch(to: switchNumber % 2 == 0 ? pdfTab : noteTabs[0], in: window, workspace: workspace, measurement: withPDF)
            }
            withPDF.finish()
            close(window, of: workspace)
        }
    }

    /// One switch: the time until the tab's document is shown, plus how late a 16 ms timer
    /// then fires.
    private func measureSwitch(to tab: UUID, in window: BenchmarkWindow, workspace: WorkspaceModel, measurement: BenchmarkMeasurement) async throws {
        try await measurement.measureFrame {
            workspace.activateTab(tab)
            try await waitUntilShown(tab, in: window, workspace: workspace)
        }
    }

    private func waitUntilShown(_ tab: UUID, in window: BenchmarkWindow, workspace: WorkspaceModel) async throws {
        _ = try await waitForValue(timeout: .seconds(20)) { () -> Bool? in
            self.layOut(window)
            let document = workspace.document(for: tab)
            if let pdfSession = document.pdfSession {
                guard let pdfView = pdfSession.pdfView, pdfView.window != nil, pdfView.bounds.height > 100, !pdfView.visiblePages.isEmpty else { return nil }
                return true
            }
            guard let session = document.markdownSession,
                  let editor = self.descendants(of: self.contentView(of: window), matching: BenchmarkTextView.self).first(where: { editor in self.text(of: editor) == session.text }),
                  self.visibleBounds(of: editor).width > 0, !self.blockViews(in: editor).isEmpty else { return nil }
            return true
        }
    }

    // MARK: A long PDF

    func testOpeningAndScrollingALongPDFWithItsPagesSidebar() async throws {
        let directory = try makeTemporaryDirectory(named: "PDFBenchmark")
        let location = try Self.makeLecturePDF(at: directory.appendingPathComponent("Lecture.pdf"), pageCount: 150)
        for run in 1...Self.runCount {
            let footprintBeforeOpening = ProcessResourceUsage.memoryFootprintBytes()
            let opening = BenchmarkMeasurement(scenario: "pdf-open", run: run)
            let session = try await PDFSession.open(location)
            let window = try host(NavigationStack {
                HStack(spacing: 0) {
                    PDFPagesSidebar(session: session, commands: PDFPageCommands(session: session), renderer: PDFThumbnailRenderer())
                        .frame(width: 210)
                    PDFPane(session: session, resolveConflict: { _ in })
                }
            })
            let pdfView = try await waitForValue(timeout: .seconds(20)) { () -> PDFView? in
                self.layOut(window)
                guard let pdfView = session.pdfView, pdfView.bounds.height > 100, !pdfView.visiblePages.isEmpty else { return nil }
                return pdfView
            }
            opening.finish()

            // Page by page to the end, as a reader turning pages does: each turn is a page
            // change PDFKit reports, which the pane, its sidebar and the session follow.
            // Scrolling the scroll view from code did not make PDFKit report page changes.
            let scrolling = BenchmarkMeasurement(scenario: "pdf-scroll", run: run)
            for pageIndex in 1..<session.document.pageCount {
                guard let page = session.document.page(at: pageIndex) else { continue }
                await scrolling.measureFrame {
                    pdfView.go(to: page)
                    self.layOut(window)
                }
            }
            scrolling.finish()
            XCTAssertGreaterThan(session.currentPageIndex, 100, "The scroll did not reach the end of the PDF.")
            close(window)
            try await reportMemoryKept(scenario: "pdf-memory-kept-after-close", run: run, since: footprintBeforeOpening)
        }
    }

    // MARK: An embedded PDF while other files change

    /// Every change another app makes in the vault raises the drawing version; the embed
    /// then checks its own file. Measured against the same time spent idle.
    func testAnEmbeddedPDFWhileOtherFilesChange() async throws {
        let directory = try makeTemporaryDirectory(named: "EmbedBenchmark")
        let location = try Self.makeScannedPDF(at: directory.appendingPathComponent("Scans.pdf"), pageCount: 30)
        for run in 1...Self.runCount {
            let model = EmbedBenchmarkModel()
            let window = try host(EmbedBenchmarkContainer(model: model, location: location))
            _ = try await waitForValue(timeout: .seconds(20)) { () -> PDFView? in
                self.layOut(window)
                return self.descendants(of: self.contentView(of: window), matching: PDFView.self).first { pdfView in !pdfView.visiblePages.isEmpty }
            }
            try await Task.sleep(for: .seconds(1))

            let idle = BenchmarkMeasurement(scenario: "embed-idle", run: run)
            for _ in 1...6 { await idle.measureFrame {}; try await Task.sleep(for: .milliseconds(500)) }
            idle.finish()

            let changes = BenchmarkMeasurement(scenario: "embed-other-files-change", run: run)
            for _ in 1...6 { await changes.measureFrame { model.drawingVersion += 1 }; try await Task.sleep(for: .milliseconds(500)) }
            changes.finish()
            close(window)
        }
    }

    // MARK: A very large canvas board

    /// Finding the cards in view among 20,000 fits in a frame at 120 Hz. This is a claim about the physical iPad, so it is
    /// checked here, by the nightly device job; the package suite checks only that the scan grows in proportion to the cards
    /// (`CanvasGeometryTests`), which holds on a runner too.
    func testFindingTheVisibleCardsOfAVeryLargeBoardFitsInAFrame() throws {
        let cardCount = 20_000
        let cardLines = (0..<cardCount).map { cardIndex in
            "{\"id\":\"\(String(format: "%016x", cardIndex))\",\"type\":\"text\",\"text\":\"Card \(cardIndex)\",\"x\":\((cardIndex % 100) * 300),\"y\":\((cardIndex / 100) * 200),\"width\":260,\"height\":140}"
        }
        let file = try CanvasFile(data: Data(("{\"nodes\":[" + cardLines.joined(separator: ",") + "],\"edges\":[]}").utf8))
        let visibleFrame = CanvasViewport(scale: 1, origin: CGPoint(x: 9_000, y: 12_000)).visibleBoardFrame(viewSize: CGSize(width: 1200, height: 900))
        let frameCount = 600
        var visibleCount = 0
        let start = ContinuousClock.now
        for frameIndex in 0..<frameCount {
            let panned = visibleFrame.offsetBy(dx: CGFloat(frameIndex), dy: 0)
            visibleCount = file.nodes.reduce(0) { count, node in count + (node.frame.intersects(panned) ? 1 : 0) }
        }
        let elapsed = ContinuousClock.now - start
        let secondsPerFrame = (Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18) / Double(frameCount)
        XCTAssertEqual(visibleCount, 4 * 5, "Only the cards in view are found: 4 columns by 5 rows here.")
        print("GRAPHITE-BENCH platform=\(Self.platformName) scenario=canvas-visible-cards cards=\(cardCount) ms_per_frame=\(String(format: "%.3f", secondsPerFrame * 1_000))")
        XCTAssertLessThan(secondsPerFrame, 0.008, "Well inside one frame at 120 Hz.")
    }

    // MARK: The map

    /// Updates of the view around the map that change nothing the map shows.
    func testUpdatesAroundTheVaultMap() async throws {
        let notes = (0..<3_000).compactMap { noteNumber -> PlacedNote? in
            guard let path = try? VaultPath("Places/Place \(noteNumber).md"),
                  let coordinate = BaseCoordinate(latitude: 46 + Double(noteNumber % 60) * 0.05, longitude: 6 + Double(noteNumber / 60) * 0.05) else { return nil }
            return PlacedNote(path: path, coordinate: coordinate)
        }
        for run in 1...Self.runCount {
            let model = MapBenchmarkModel()
            let window = try host(MapBenchmarkContainer(model: model, notes: notes))
            try await Task.sleep(for: .seconds(2))
            layOut(window)
            let updates = BenchmarkMeasurement(scenario: "map-updates", run: run)
            for _ in 1...40 { await updates.measureFrame { model.unrelatedCounter += 1 } }
            updates.finish()
            close(window)
        }
    }

    // MARK: Content

    /// The line at the middle of the screen and where it shows, to tell a scroll that moved
    /// the text by the amount scrolled from one where the text jumped.
    private func scrollAnchor(in editor: BenchmarkTextView) -> ScrollAnchor? {
        guard let textLayoutManager = editor.textLayoutManager else { return nil }
        let middle = scrollOffset(of: editor) + visibleBounds(of: editor).height / 2 - textContainerTop(of: editor)
        guard let fragment = textLayoutManager.textLayoutFragment(for: CGPoint(x: 1, y: middle)) else { return nil }
        let location = fragment.rangeInElement.location
        return screenPosition(of: location, in: editor).map { position in ScrollAnchor(location: location, screenPosition: position) }
    }

    private func screenPosition(of location: NSTextLocation, in editor: BenchmarkTextView) -> CGFloat? {
        guard let fragment = editor.textLayoutManager?.textLayoutFragment(for: location) else { return nil }
        return fragment.layoutFragmentFrame.minY + textContainerTop(of: editor) - scrollOffset(of: editor)
    }

    #if canImport(UIKit)
    private func textContainerTop(of editor: MarkdownTextView) -> CGFloat { editor.textContainerInset.top }
    #else
    private func textContainerTop(of editor: MarkdownMacTextView) -> CGFloat { editor.textContainerOrigin.y }
    #endif

    /// A lecture note with properties and, in every section, the elements a lecture has:
    /// headings, emphasis, links, inline and display math, lists, tasks, a callout, code
    /// and a table. With `calloutsHoldAList`, each callout holds a list of two items under
    /// its paragraph, text of several blocks.
    static func longLectureNote(sectionCount: Int, calloutsHoldAList: Bool = false) -> String {
        var lines = ["---", "title: Inverter delay and sizing", "course: EE-330 Digital IC Design", "lecture: 6", "due: 2026-10-07",
                     "reviewed: false", "score: 8.5", "tags:", "  - lecture", "  - delay", "aliases:", "  - Inverter sizing lecture", "---", ""]
        for section in 1...sectionCount {
            var section = [
                "## Section \(section)", "",
                "The **propagation delay** of an inverter driving a load of $C_L$ is set by its [[RC model]] and the *effective* resistance $R_{eq}$ of the transistor that switches. Section \(section) works through a chain of inverters sized by logical effort, with `t_p = 0.69 R C`.",
                "",
                "A second paragraph links to [the slides](https://example.com/slides/\(section)) and to [[Static logic#Section \(section)]], and states that the energy per transition is $E = C_L V_{DD}^2$, independent of the size.",
                "",
                "- Size the first stage for the input capacitance",
                "- Keep the stage effort near four",
                "  - nested: the parasitic delay adds $p$",
                "- Count the stages: $N = \\log_4 F$",
                "",
                "- [ ] Redo exercise \(section).a",
                "- [x] Read chapter \(section)",
                "",
                "> [!tip] Rule of thumb \(section)",
                "> A fanout of four gives a delay close to the optimum, whatever the technology.",
                "",
                "```verilog",
                "module inverter_chain_\(section) (input a, output y);",
                "  wire [3:0] stage;",
                "  assign stage[0] = ~a;",
                "  assign stage[1] = ~stage[0];",
                "  assign y = ~stage[1];",
                "endmodule",
                "```",
                "",
                "| Stage | Size | Delay |",
                "| --- | --- | --- |",
                "| 1 | 1 | 5 ps |",
                "| 2 | 4 | 5 ps |",
                "| 3 | 16 | 5 ps |",
                "",
                "$$",
                "t_p = 0.69\\, R_{eq} \\left( C_{int} + C_L \\right)",
                "$$",
                "",
            ]
            if calloutsHoldAList, let paragraph = section.firstIndex(where: { line in line.hasPrefix("> A fanout of four") }) {
                section.insert(contentsOf: ["> - Size each stage for the load it drives", "> - Check the last stage against $C_L$"], at: paragraph + 1)
            }
            lines += section
        }
        return lines.joined(separator: "\n")
    }

    /// A lecture handout: fifty lines of text and a figure on every page, so PDFKit has text
    /// to lay out and drawing to do on each.
    static func makeLecturePDF(at location: URL, pageCount: Int) throws -> URL {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        let font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
        for pageIndex in 0..<pageCount {
            context.beginPDFPage(nil)
            for lineIndex in 0..<50 {
                let text = NSAttributedString(string: "Page \(pageIndex + 1), line \(lineIndex + 1): the delay of a chain of inverters is least when every stage bears the same effort.",
                                              attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
                context.textPosition = CGPoint(x: 54, y: 740 - CGFloat(lineIndex) * 12)
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
            for barIndex in 0..<24 {
                context.setFillColor(CGColor(red: CGFloat(barIndex) / 24, green: 0.4, blue: 1 - CGFloat(barIndex) / 24, alpha: 1))
                context.fill(CGRect(x: 54 + CGFloat(barIndex) * 21, y: 60, width: 16, height: 20 + CGFloat((barIndex * 7 + pageIndex) % 60)))
            }
            context.endPDFPage()
        }
        context.closePDF()
        return location
    }

    /// A scanned handout: one large picture per page that does not compress, about 1 MB a
    /// page, as a scanned textbook has.
    static func makeScannedPDF(at location: URL, pageCount: Int) throws -> URL {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        let pixelWidth = 600, pixelHeight = 600
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<pageCount {
            var pixels = [UInt8](repeating: 0, count: pixelWidth * pixelHeight * 4)
            for pixelIndex in pixels.indices { pixels[pixelIndex] = UInt8.random(in: 0...255, using: &generator) }
            let provider = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
            let picture = try XCTUnwrap(CGImage(width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixelWidth * 4,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
            context.beginPDFPage(nil)
            context.draw(picture, in: CGRect(x: 6, y: 96, width: 600, height: 600))
            context.endPDFPage()
        }
        context.closePDF()
        return location
    }

    /// Closes the window as the app does: its views go, then its workspace hears that it closed
    /// and lets go of the editors it kept for its tabs.
    private func close(_ window: BenchmarkWindow, of workspace: WorkspaceModel) {
        close(window)
        workspace.windowDidClose()
    }

    /// The memory still taken a moment after a document's window closed, against before it opened.
    private func reportMemoryKept(scenario: String, run: Int, since footprintBeforeOpening: UInt64) async throws {
        try await Task.sleep(for: .seconds(1.5))
        let kept = (Double(ProcessResourceUsage.memoryFootprintBytes()) - Double(footprintBeforeOpening)) / 1_048_576
        print("GRAPHITE-BENCH platform=\(Self.platformName) scenario=\(scenario) run=\(run) kept_mb=\(String(format: "%.2f", kept))")
    }

    // MARK: Waiting

    private func waitForValue<Value>(timeout: Duration, _ value: () -> Value?) async throws -> Value {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if let found = value() { return found }
            try await Task.sleep(for: .milliseconds(2))
        }
        return try XCTUnwrap(value(), "Timed out after \(timeout).")
    }

    private func makeTemporaryDirectory(named name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectories.append(directory)
        return directory
    }

    // MARK: Platform

    #if canImport(UIKit)
    typealias BenchmarkTextView = MarkdownTextView
    typealias BenchmarkWindow = UIWindow

    /// The hosted tests always run inside the app, so a window scene is there to show the window in.
    private func host(_ view: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let isPhone = UIDevice.current.userInterfaceIdiom == .phone
        window.frame = CGRect(origin: .zero, size: isPhone ? scene.effectiveGeometry.coordinateSpace.bounds.size : Self.windowSize)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(rootView: AnyView(view))
        window.makeKeyAndVisible()
        windows.append(window)
        return window
    }

    private func close(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        windows.removeAll { openWindow in openWindow === window }
    }

    private func contentView(of window: UIWindow) -> UIView { window }
    private func layOut(_ window: UIWindow) { window.layoutIfNeeded() }

    private func descendants<Found: UIView>(of parent: UIView, matching type: Found.Type) -> [Found] {
        parent.subviews.flatMap { child in ((child as? Found).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }

    private func text(of editor: MarkdownTextView) -> String { editor.text }
    private func select(_ range: NSRange, in editor: MarkdownTextView) { editor.selectedRange = range }
    private func focus(_ editor: MarkdownTextView) { editor.beginEditing() }
    private func type(_ text: String, in editor: MarkdownTextView) { editor.insertText(text); editor.layoutIfNeeded() }

    /// SwiftUI's hosted views, which Live Preview places in the text view for its blocks.
    private func blockViews(in editor: MarkdownTextView) -> [UIView] {
        editor.subviews.filter { subview in
            var responder = subview.next
            while let currentResponder = responder, !(currentResponder is UIView) {
                if currentResponder is UIViewController { return true }
                responder = currentResponder.next
            }
            return false
        }
    }

    private func visibleBounds(of scrollView: UIScrollView) -> CGRect { scrollView.bounds }
    private func scrollOffset(of scrollView: UIScrollView) -> CGFloat { scrollView.contentOffset.y }
    private func documentHeight(of scrollView: UIScrollView) -> CGFloat { scrollView.contentSize.height + scrollView.adjustedContentInset.bottom }

    private func scroll(_ scrollView: UIScrollView, to offset: CGFloat) {
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: offset), animated: false)
        scrollView.layoutIfNeeded()
    }
    #else
    typealias BenchmarkTextView = MarkdownMacTextView
    typealias BenchmarkWindow = NSWindow

    private func host(_ view: some View) throws -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: Self.windowSize), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: AnyView(view))
        windows.append(window)
        layOut(window)
        return window
    }

    private func close(_ window: NSWindow) {
        window.contentView = nil
        window.close()
        windows.removeAll { openWindow in openWindow === window }
    }

    private func contentView(of window: NSWindow) -> NSView { window.contentView ?? NSView() }

    private func layOut(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }

    private func descendants<Found: NSView>(of parent: NSView, matching type: Found.Type) -> [Found] {
        parent.subviews.flatMap { child in ((child as? Found).map { [$0] } ?? []) + descendants(of: child, matching: type) }
    }

    private func text(of editor: MarkdownMacTextView) -> String { editor.string }
    private func select(_ range: NSRange, in editor: MarkdownMacTextView) { editor.setSelectedRange(range) }
    private func focus(_ editor: MarkdownMacTextView) { editor.window?.makeFirstResponder(editor) }

    private func type(_ text: String, in editor: MarkdownMacTextView) {
        editor.insertText(text, replacementRange: editor.selectedRange())
        editor.enclosingScrollView?.layoutSubtreeIfNeeded()
        editor.window?.displayIfNeeded()
    }

    /// SwiftUI's hosted views, which Live Preview places in the text view for its blocks:
    /// `NSHostingView` itself before 50fce43, its subclass `RenderedBlockHostingView` since.
    private func blockViews(in editor: MarkdownMacTextView) -> [NSView] {
        editor.subviews.filter { subview in
            let typeName = String(describing: Swift.type(of: subview))
            return typeName.hasPrefix("NSHostingView") || typeName == "RenderedBlockHostingView"
        }
    }

    private func enclosingScrollView(of view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.enclosingScrollView
    }

    private func visibleBounds(of view: NSView) -> CGRect { enclosingScrollView(of: view)?.contentView.bounds ?? view.bounds }
    private func scrollOffset(of view: NSView) -> CGFloat { enclosingScrollView(of: view)?.contentView.bounds.minY ?? 0 }
    private func documentHeight(of view: NSView) -> CGFloat { enclosingScrollView(of: view)?.documentView?.frame.height ?? view.frame.height }

    private func scroll(_ view: NSView, to offset: CGFloat) {
        guard let scrollView = enclosingScrollView(of: view) else { return }
        scrollView.contentView.scroll(to: NSPoint(x: scrollView.contentView.bounds.minX, y: offset))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        scrollView.layoutSubtreeIfNeeded()
        scrollView.window?.displayIfNeeded()
    }
    #endif
}

/// One scenario's run: wall time, processor time of every thread, memory footprint, and
/// the cost of each frame it measured.
@MainActor
final class BenchmarkMeasurement {
    private let scenario: String
    private let run: Int
    private let startTime = ContinuousClock.now
    private let startProcessorSeconds = ProcessResourceUsage.processorSeconds()
    private let startMainThreadSeconds = ProcessResourceUsage.mainThreadProcessorSeconds()
    private let startFootprintBytes = ProcessResourceUsage.memoryFootprintBytes()
    private var peakFootprintBytes: UInt64
    private var frameDurations: [Duration] = []

    init(scenario: String, run: Int) {
        self.scenario = scenario
        self.run = run
        peakFootprintBytes = startFootprintBytes
    }

    /// The step's own work, and the main thread's work it set off, measured as how late a
    /// timer then fires.
    func measureFrame(_ step: () async throws -> Void) async rethrows {
        let stepStart = ContinuousClock.now
        try await step()
        let stepEnd = ContinuousClock.now
        try? await Task.sleep(for: PerformanceBenchmarkTests.frameIntervalForMeasurement)
        let lateness = max(.zero, stepEnd.duration(to: .now) - PerformanceBenchmarkTests.frameIntervalForMeasurement)
        frameDurations.append(stepStart.duration(to: stepEnd) + lateness)
        peakFootprintBytes = max(peakFootprintBytes, ProcessResourceUsage.memoryFootprintBytes())
    }

    /// Counts the frame `other` measured last in this measurement too.
    func recordFrame(from other: BenchmarkMeasurement) {
        if let frame = other.frameDurations.last { frameDurations.append(frame) }
        peakFootprintBytes = max(peakFootprintBytes, other.peakFootprintBytes)
    }

    func finish() {
        let wallMilliseconds = Self.milliseconds(startTime.duration(to: .now))
        let processorMilliseconds = (ProcessResourceUsage.processorSeconds() - startProcessorSeconds) * 1_000
        let mainThreadMilliseconds = (ProcessResourceUsage.mainThreadProcessorSeconds() - startMainThreadSeconds) * 1_000
        let endFootprintBytes = ProcessResourceUsage.memoryFootprintBytes()
        peakFootprintBytes = max(peakFootprintBytes, endFootprintBytes)
        let sortedFrames = frameDurations.map(Self.milliseconds).sorted()
        func percentile(_ fraction: Double) -> Double {
            sortedFrames.isEmpty ? 0 : sortedFrames[min(sortedFrames.count - 1, Int((Double(sortedFrames.count - 1) * fraction).rounded()))]
        }
        let megabyte = 1_048_576.0
        let fields: [(String, String)] = [
            ("platform", PerformanceBenchmarkTests.platformNameForMeasurement), ("scenario", scenario), ("run", "\(run)"),
            ("wall_ms", Self.format(wallMilliseconds)), ("main_cpu_ms", Self.format(mainThreadMilliseconds)), ("cpu_ms", Self.format(processorMilliseconds)),
            ("cpu_share", Self.format(wallMilliseconds > 0 ? processorMilliseconds / wallMilliseconds : 0)),
            ("footprint_start_mb", Self.format(Double(startFootprintBytes) / megabyte)),
            ("footprint_peak_mb", Self.format(Double(peakFootprintBytes) / megabyte)),
            ("footprint_growth_mb", Self.format((Double(peakFootprintBytes) - Double(startFootprintBytes)) / megabyte)),
            ("frames", "\(sortedFrames.count)"), ("frame_median_ms", Self.format(percentile(0.5))),
            ("frame_p95_ms", Self.format(percentile(0.95))), ("frame_max_ms", Self.format(sortedFrames.last ?? 0)),
            ("frames_over_16ms", "\(sortedFrames.filter { frame in frame > 16 }.count)"),
        ]
        print("GRAPHITE-BENCH " + fields.map { name, value in "\(name)=\(value)" }.joined(separator: " "))
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    private static func format(_ value: Double) -> String { String(format: "%.2f", value) }
}

struct ScrollAnchor {
    let location: NSTextLocation
    let screenPosition: CGFloat
}

/// How far the text moved on screen beyond what each scroll step asked for: a jump the
/// person sees as the note leaping, because TextKit laid out text above with another
/// height than it had estimated, or a block's view took another height than its source.
@MainActor
final class ScrollJumpRecord {
    private let scenario: String
    private let run: Int
    private var jumps: [CGFloat] = []

    init(scenario: String, run: Int) {
        self.scenario = scenario
        self.run = run
    }

    func record(_ anchor: ScrollAnchor, movedTo screenPosition: CGFloat?, scrolledBy distance: CGFloat) {
        guard let screenPosition else { return }
        jumps.append(abs(screenPosition - (anchor.screenPosition - distance)))
    }

    /// A move already measured, such as the largest of a frame's lines.
    func record(jump: CGFloat) {
        jumps.append(jump)
    }

    func finish() {
        let fields = [
            "platform=\(PerformanceBenchmarkTests.platformNameForMeasurement)", "scenario=\(scenario)", "run=\(run)", "steps=\(jumps.count)",
            "jumps_over_2pt=\(jumps.filter { jump in jump > 2 }.count)", "jumps_over_50pt=\(jumps.filter { jump in jump > 50 }.count)",
            String(format: "jump_max_pt=%.1f", jumps.max() ?? 0), String(format: "jump_total_pt=%.1f", jumps.reduce(0, +)),
        ]
        print("GRAPHITE-BENCH " + fields.joined(separator: " "))
    }
}

extension PerformanceBenchmarkTests {
    nonisolated static var frameIntervalForMeasurement: Duration { frameInterval }
    nonisolated static var platformNameForMeasurement: String { platformName }
}

/// The process's processor time and memory footprint, as Instruments and Xcode's gauges
/// report them.
enum ProcessResourceUsage {
    static func processorSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
            + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
    }

    /// The main thread's own processor time, which the app's other threads, and on the
    /// simulator the system's, do not blur. Read on the main thread.
    static func mainThreadProcessorSeconds() -> Double {
        var information = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let thread = pthread_mach_thread_np(pthread_self())
        let result = withUnsafeMutablePointer(to: &information) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), reboundPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(information.user_time.seconds) + Double(information.user_time.microseconds) / 1_000_000
            + Double(information.system_time.seconds) + Double(information.system_time.microseconds) / 1_000_000
    }

    static func memoryFootprintBytes() -> UInt64 {
        var information = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &information) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), reboundPointer, &count)
            }
        }
        return result == KERN_SUCCESS ? information.phys_footprint : 0
    }
}

@MainActor @Observable
private final class EmbedBenchmarkModel {
    var drawingVersion = 0
}

private struct EmbedBenchmarkContainer: View {
    let model: EmbedBenchmarkModel
    let location: URL

    var body: some View {
        ScrollView {
            EmbeddedPDFViewer(location: location, drawingVersion: model.drawingVersion, openInPane: { _ in })
                .padding()
        }
    }
}

@MainActor @Observable
private final class MapBenchmarkModel {
    var unrelatedCounter = 0
}

private struct MapBenchmarkContainer: View {
    let model: MapBenchmarkModel
    let notes: [PlacedNote]
    @State private var locationControl = MapUserLocationControl()

    var body: some View {
        VStack(spacing: 0) {
            Text("\(model.unrelatedCounter) updates")
            NotesMapView(notes: notes, title: { path in path.stem }, highlightedPath: notes.first?.path, accent: .blue, open: { _ in }, fitRequest: 0,
                         locationControl: locationControl, deviceLocation: nil)
        }
    }
}
