/**
 * File: LongNoteSwitchHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: On the iPad and the iPhone, a very long note that was dragged through keeps its place through a visit to the
 *              reading view, and its editor comes back with the layout it had.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

/// Dragged through by its scroll bar, a very long note has places TextKit estimated, and asked by height it names text many
/// sections away: the reading view opened 38 sections too early on the iPhone, and the note came back 220 sections too early on
/// the iPad (Docs/Snappiness-iPhone-and-iPad-todo.md, section 13).
@MainActor
final class LongNoteSwitchHostedTests: XCTestCase {
    private static let sectionCount = 1_500
    private static let markersInSection = 8

    /// A marker of its own for each stretch of the note, as `ViewModeSwitchHostedWindow` reads them: K100a, K101a.
    private static func marker(_ index: Int) -> String {
        let letters = Array("abdefhkmnrtuwx")
        return "K\(100 + index % 900)\(letters[index / 900])"
    }

    private static let source = (0..<sectionCount).map { section in
        let markers = (0..<markersInSection).map { index in marker(section * markersInSection + index) }
        return "## \(markers[0]) heading\n\n\(markers[1]) the delay of a stage \(markers[2]) is **least** when all of \(markers[3]) them bear the same "
            + "\(markers[4]) effort, as `t_p` shows \(markers[5]) for a chain of any length.\n\n- \(markers[6]) point\n- \(markers[7]) point\n"
    }.joined(separator: "\n")

    /// The app's root view over a vault with one very long note, in Live Preview.
    private func openLongNote() async throws -> ViewModeSwitchHostedWindow {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "LongNoteSwitch", for: self)
        try Data(Self.source.utf8).write(to: vault.root.appendingPathComponent("Long.md"))
        let workspace = device.makeWorkspace()
        workspace.preferences.library.presentation = .list
        try await workspace.openFolderAsVault(vault.root)
        try await waitUntil("the vault's index is built", timeoutSeconds: 60) { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        await workspace.open(try VaultPath("Long.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .livePreview
        let window = try ReleaseVaultWindow.show(GraphiteRootView(workspace: workspace), for: self)
        try await waitUntil("the editor is shown") { ReleaseVaultViews.noteTextView(in: window) != nil }
        _ = try await MainThreadQuietWatch(window: window, quietStepsToStop: 60).measure {}
        let textView = try XCTUnwrap(ReleaseVaultViews.noteTextView(in: window))
        let visibleTop = textView.convert(CGPoint(x: 0, y: textView.contentOffset.y + textView.adjustedContentInset.top), to: window).y
        return ViewModeSwitchHostedWindow(workspace: workspace, window: window, session: session, readTop: visibleTop)
    }

    /// Drags the scroll bar in steps to `part` of the note's height, as it is estimated on the way.
    private func dragScrollBar(to part: CGFloat, in pane: ViewModeSwitchHostedWindow) async throws {
        let textView = try XCTUnwrap(pane.editor)
        _ = await SteadyFrameWork.run(frames: 120) { frame in
            guard frame.isMultiple(of: 4) else { return }
            textView.contentOffset.y = (textView.contentSize.height - textView.bounds.height) * part * CGFloat(frame) / 120
        }
        try await pane.settle(quietSteps: 100)
        try await bringMarkedLineToTheTop(of: textView, in: pane)
    }

    /// Scrolls on by less than a few lines, so a line with a marker is the first one, whole. A switch keeps the line the top
    /// edge cuts still, and the lines below it move by the views' different spacing: without this the test read those for it.
    private func bringMarkedLineToTheTop(of scroller: UIScrollView, in pane: ViewModeSwitchHostedWindow) async throws {
        let first = try XCTUnwrap(try pane.markerPositions().values.min())
        scroller.contentOffset.y += first - pane.readTop - Self.lineMiddleBelowTop
        try await pane.settle(quietSteps: 100)
    }

    /// The middle of a line's capitals is this far below the top edge when the whole line shows.
    private static let lineMiddleBelowTop: CGFloat = 14

    private func switchKeepingLines(to mode: NoteViewMode, in pane: ViewModeSwitchHostedWindow, _ message: String,
                                    file: StaticString = #filePath, line: UInt = #line) async throws {
        let rule = ViewModeSwitchPlaceHostedTests.lineRule
        let linesRead = rule.linesRead(try pane.markerPositions(), readTop: pane.readTop)
        XCTAssertFalse(linesRead.isEmpty, "No line read before \(message)", file: file, line: line)
        pane.session.viewMode = mode
        try await pane.settle(quietSteps: 100)
        let samples = [(moment: "settled", positions: try pane.markerPositions())]
        let failures = linesRead.compactMap { marker, yBefore in rule.moveFailure(of: marker, from: yBefore, in: samples, through: message) }
        if failures.count == linesRead.count { XCTFail(failures.joined(separator: ", or "), file: file, line: line) }
    }

    func testAPassageDraggedToStaysThroughAVisitToTheReadingView() async throws {
        for part in [0.4, 0.5, 0.7] as [CGFloat] {
            let pane = try await openLongNote()
            try await dragScrollBar(to: part, in: pane)
            try await switchKeepingLines(to: .reading, in: pane, "Live Preview → reading at \(part)")
            try await switchKeepingLines(to: .livePreview, in: pane, "reading → Live Preview at \(part)")
            pane.window.isHidden = true
        }
    }

    func testAPassageScrolledToInTheReadingViewIsWhereTheEditorShowsIt() async throws {
        for distance in [1_500, 60_000, -60_000] as [CGFloat] {
            let pane = try await openLongNote()
            try await dragScrollBar(to: 0.5, in: pane)
            try await switchKeepingLines(to: .reading, in: pane, "Live Preview → reading before \(distance)")
            let scroller = try XCTUnwrap(tallestScroller(in: pane.window))
            _ = await SteadyFrameWork.run(frames: 30) { _ in scroller.contentOffset.y += distance / 30 }
            try await pane.settle(quietSteps: 100)
            try await bringMarkedLineToTheTop(of: scroller, in: pane)
            try await switchKeepingLines(to: .livePreview, in: pane, "reading → Live Preview after \(distance)")
            pane.window.isHidden = true
        }
    }

    /// The editor's text view went to a width of 0 with its new container, and TextKit laid the whole note out again.
    func testTheEditorKeepsItsWidthWhileTheReadingViewShows() async throws {
        let pane = try await openLongNote()
        let textView = try XCTUnwrap(pane.editor)
        let width = textView.bounds.width
        var widths: Set<CGFloat> = []
        let observation = textView.layer.observe(\.bounds, options: [.new]) { _, change in
            guard let bounds = change.newValue else { return }
            MainActor.assumeIsolated { _ = widths.insert(bounds.width) }
        }
        for mode in [NoteViewMode.reading, .livePreview] {
            pane.session.viewMode = mode
            try await pane.settle(quietSteps: 100)
        }
        observation.invalidate()
        XCTAssertTrue(pane.editor === textView, "The editor is kept")
        XCTAssertTrue(widths.subtracting([width]).isEmpty, "Widths on the way: \(widths), \(width) before")
    }

    private func tallestScroller(in window: UIWindow) -> UIScrollView? {
        var found: [UIScrollView] = [], left: [UIView] = [window]
        while let view = left.popLast() {
            if let scroller = view as? UIScrollView { found.append(scroller) }
            left += view.subviews
        }
        return found.max { left, right in left.contentSize.height < right.contentSize.height }
    }
}
#endif
