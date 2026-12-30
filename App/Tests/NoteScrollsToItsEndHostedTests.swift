/**
 * File: NoteScrollsToItsEndHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: A finger's flings bring a long note of tables to the end of its text in Live Preview and in Reading, a
 *              finger on the scroll bar does so too, and a note being written stays where it is scrolled.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import XCTest
import UIKit
import GraphiteCore
#if canImport(GraphiteFixtures)
import GraphiteFixtures
#endif
@testable import GraphiteUI

@MainActor
final class NoteScrollsToItsEndHostedTests: XCTestCase {
    /// More than the note needs, so a note that ends too early fails rather than runs on.
    private static let mostFlings = 40

    func testFlingsReachTheEndOfANoteOfTablesInLivePreview() async throws {
        let pass = try await openedNoteOfTables(in: .livePreview)
        let textView = try XCTUnwrap(ReleaseVaultViews.noteTextView(in: pass.window))
        try await flingUntilNothingMoves(textView, in: pass.window)
        let lastLine = try XCTUnwrap(lastLineBottom(of: textView), "The note's last line is laid out")
        let visibleBottom = textView.contentOffset.y + textView.bounds.height - textView.adjustedContentInset.bottom
        XCTAssertLessThanOrEqual(lastLine, visibleBottom, "The last line is in sight once the note scrolls no further.")
    }

    func testFlingsReachTheEndOfANoteOfTablesInReading() async throws {
        let pass = try await openedNoteOfTables(in: .reading)
        let session = try XCTUnwrap(pass.workspace.markdownSession)
        let scroller = try await shownReadingPage(in: pass.window)
        try await flingUntilNothingMoves(scroller, in: pass.window)
        let lastBlock = try XCTUnwrap(session.readingPosition.blockLocations.last?.blockIdentifier)
        let frame = try XCTUnwrap(session.readingPosition.frame(ofBlock: lastBlock), "The note's last block is laid out")
        XCTAssertLessThanOrEqual(frame.maxY, scroller.bounds.height - scroller.adjustedContentInset.bottom,
                                 "The last block is in sight once the note scrolls no further.")
    }

    /// The stack counts the tables it has not made too high, so the bar brings the page below the text while the finger is
    /// still on it. The view must not look for its way back before the finger lets go.
    func testTheScrollBarDraggedToTheEndShowsTheLastWordsInReading() async throws {
        let pass = try await openedNoteWithTablesLast(in: .reading)
        let session = try XCTUnwrap(pass.workspace.markdownSession)
        let scroller = try await shownReadingPage(in: pass.window)
        try await dragScrollBarToTheEnd(of: scroller, in: pass.window)
        let lastBlock = try XCTUnwrap(session.readingPosition.blockLocations.last?.blockIdentifier)
        try await waitUntil("the last words are in sight") {
            guard !scroller.isTracking, !scroller.isDecelerating, let frame = session.readingPosition.frame(ofBlock: lastBlock) else { return false }
            return frame.maxY > 0 && frame.maxY <= scroller.bounds.height - scroller.adjustedContentInset.bottom
        }
    }

    /// The tables and formulas near the end take their measured heights once the bar is there, and the end moves on.
    func testTheScrollBarDraggedToTheEndShowsTheLastWordsInLivePreview() async throws {
        let pass = try await openedNoteWithTablesLast(in: .livePreview)
        let textView = try XCTUnwrap(ReleaseVaultViews.noteTextView(in: pass.window))
        try await dragScrollBarToTheEnd(of: textView, in: pass.window)
        try await waitUntil("the last words are in sight") {
            guard !textView.isTracking, !textView.isDecelerating, let lastLine = self.lastLineBottom(of: textView) else { return false }
            let visibleTop = textView.contentOffset.y + textView.adjustedContentInset.top
            return lastLine > visibleTop && lastLine <= textView.contentOffset.y + textView.bounds.height - textView.adjustedContentInset.bottom
        }
        await expectNoLayoutAtRest(of: textView, in: pass.window)

        // In some runs every block has its height before the finger lets go: the end is moved on here once more for certain.
        let formerOffset = textView.contentOffset.y
        textView.roomAddedForShownText += 300
        textView.layoutIfNeeded()
        XCTAssertEqual(textView.contentOffset.y, formerOffset + 300, accuracy: 1, "The view goes on with the note's end.")
    }

    /// The note's height is put right in the layout pass itself (`reachEndOfText`): were UIKit to lower it again each time, the
    /// main thread would be busy for as long as the note is open.
    func testANoteAtItsEndIsLaidOutNoFurther() async throws {
        let guide = try await openedNoteOfTables(in: .livePreview)
        let guideTextView = try XCTUnwrap(ReleaseVaultViews.noteTextView(in: guide.window))
        try await flingUntilNothingMoves(guideTextView, in: guide.window)
        await expectNoLayoutAtRest(of: guideTextView, in: guide.window)

        let tables = try await openedNoteWithTablesLast(in: .livePreview)
        let tablesTextView = try XCTUnwrap(ReleaseVaultViews.noteTextView(in: tables.window))
        try await flingUntilNothingMoves(tablesTextView, in: tables.window)
        await expectNoLayoutAtRest(of: tablesTextView, in: tables.window)
    }

    /// Counts the layout passes of two seconds, after one in which the last blocks may still settle.
    private func expectNoLayoutAtRest(of textView: MarkdownTextView, in window: UIWindow, file: StaticString = #filePath, line: UInt = #line) async {
        let time = SynthesizedTouches(window: window)
        await time.hold(seconds: 1)
        let didLayout = textView.didLayout
        defer { textView.didLayout = didLayout }
        var passCount = 0
        textView.didLayout = { textView in
            passCount += 1
            didLayout?(textView)
        }
        await time.hold(seconds: 2)
        XCTAssertLessThanOrEqual(passCount, 5, "A note at rest is not laid out over and over.", file: file, line: line)
        let restingPassCount = passCount
        textView.setNeedsLayout()
        textView.layoutIfNeeded()
        XCTAssertGreaterThan(passCount, restingPassCount, "The passes are counted.", file: file, line: line)
    }

    /// The rendered blocks take their heights as they come on screen, and a layout pass after such a change, as after this one
    /// of the text's margin, made UIKit scroll to the cursor.
    func testANoteBeingWrittenStaysWhereAFingerScrolledIt() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let pass = try await ReleaseVaultPass.open(for: self)
        let path = try VaultPath("README.md")
        await pass.workspace.open(path, placement: .currentTab)
        try await waitUntil("the note's editor is shown") {
            pass.workspace.markdownSession?.path == path && ReleaseVaultViews.noteTextView(in: pass.window) != nil
        }
        let textView = try XCTUnwrap(ReleaseVaultViews.noteTextView(in: pass.window))
        textView.beginEditing()
        XCTAssertTrue(textView.isFirstResponder)
        XCTAssertEqual(textView.selectedRange.location, 0, "The cursor is at the note's start")
        for _ in 1...3 {
            try await fling(textView, in: pass.window)
            let offset = textView.contentOffset.y
            XCTAssertFalse(try isCursorInSight(of: textView))
            textView.textContainerInset.bottom += 40
            await SynthesizedTouches(window: pass.window).hold(seconds: 0.5)
            XCTAssertEqual(textView.contentOffset.y, offset, accuracy: 50, "The page stays where the finger left it.")
        }
        textView.insertText("Typed")
        try await waitUntil("the words typed are in sight") { try self.isCursorInSight(of: textView) }
    }

    private func isCursorInSight(of textView: MarkdownTextView) throws -> Bool {
        let caret = textView.caretRect(for: try XCTUnwrap(textView.selectedTextRange).end)
        return textView.bounds.inset(by: textView.adjustedContentInset).intersects(caret)
    }

    private func scrollBarFrame(of scroller: UIScrollView, in window: UIWindow) -> CGRect? {
        scroller.subviews.filter { view in String(describing: type(of: view)).contains("ScrollIndicator") }
            .map { view in view.convert(view.bounds, to: window) }.first { frame in frame.height > frame.width }
    }

    /// Holds the scroll bar as a finger does, slides it to the screen's bottom edge and rests there before letting go. Not
    /// higher: as the note's height changes, UIKit leaves the bar some points above the finger. On the short screen of a
    /// closed iPhone Duo a finger 40 points above the edge left it before its end, one at most 30 above never did.
    private func dragScrollBarToTheEnd(of scroller: UIScrollView, in window: UIWindow) async throws {
        // The bar shows once the page moves.
        let touches = SynthesizedTouches(window: window)
        let x = scroller.convert(scroller.bounds, to: window).minX + 10
        await touches.move(paths: [(CGPoint(x: x, y: 600), CGPoint(x: x, y: 560))], steps: 6, stepSeconds: 0.016, holdSeconds: 0.05)
        let bar = try XCTUnwrap(scrollBarFrame(of: scroller, in: window), "The scroll bar is shown")
        touches.begin(at: [CGPoint(x: bar.midX, y: bar.midY)])
        await touches.hold(seconds: 0.6)
        await touches.slide(to: [CGPoint(x: bar.midX, y: window.bounds.height - 2)], steps: 25)
        XCTAssertGreaterThan(scroller.contentOffset.y, 3 * scroller.bounds.height, "The note is far down while the finger is on the bar.")
        await touches.hold(seconds: 0.4)
        touches.end()
    }

    /// Paragraphs, and after them tables of long cells, whose heights are known only once they are made.
    private func openedNoteWithTablesLast(in mode: NoteViewMode) async throws -> ReleaseVaultPass {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let sentence = "The quick brown fox jumps over the lazy dog while the note goes on for a line or two more on a narrow phone, so that every paragraph wraps. "
        let longCell = String(repeating: sentence, count: 5), paragraph = String(repeating: sentence, count: 4)
        let table = "| A | B | C |\n| --- | --- | --- |\n" + (1...6).map { row in "| \(row) | \(longCell) | c |" }.joined(separator: "\n")
        let callout = "> [!tip]+ Open\n> \(paragraph)\n>\n> > [!quote] Inner\n> > \(sentence)"
        let formula = "$$\n\\sum_{i=1}^{n} \\frac{x_i}{1 + x_i^2}\n$$"
        let blocks = Array(repeating: paragraph, count: 30) + Array(repeating: [table, callout, formula], count: 6).flatMap(\.self) + ["The very last words."]
        let pass = try await ReleaseVaultPass.open(for: self)
        try Data(blocks.joined(separator: "\n\n").utf8).write(to: pass.vaultRoot.appendingPathComponent("Tables last.md"))
        let path = try VaultPath("Tables last.md")
        await pass.workspace.open(path, placement: .currentTab)
        try await waitUntil("the note's editor is shown") {
            pass.workspace.markdownSession?.path == path && ReleaseVaultViews.noteTextView(in: pass.window) != nil
        }
        pass.workspace.markdownSession?.viewMode = mode
        return pass
    }

    private func openedNoteOfTables(in mode: NoteViewMode) async throws -> ReleaseVaultPass {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let pass = try await ReleaseVaultPass.open(for: self, vault: FixtureFolders.guideVault(ofDevice: "iPhone"))
        let path = try VaultPath("Everything you can learn.md")
        await pass.workspace.open(path, placement: .currentTab)
        try await waitUntil("the note's editor is shown") {
            pass.workspace.markdownSession?.path == path && ReleaseVaultViews.noteTextView(in: pass.window) != nil
        }
        pass.workspace.markdownSession?.viewMode = mode
        return pass
    }

    /// The reading view's scroll view once it shows the note. It is hidden while its text is placed, with its first blocks laid
    /// out already, and the strip of tabs in the window's bar is then the scroll view that covers the most.
    private func shownReadingPage(in window: UIWindow) async throws -> UIScrollView {
        func page() -> UIScrollView? {
            guard let scroller = ReleaseVaultScrolling.pageScroller(in: window), !(scroller is MarkdownTextView),
                  scroller.contentSize.height > scroller.bounds.height else { return nil }
            return scroller
        }
        try await waitUntil("the reading view shows the note") { page() != nil }
        return try XCTUnwrap(page())
    }

    private func flingUntilNothingMoves(_ scroller: UIScrollView, in window: UIWindow, file: StaticString = #filePath, line: UInt = #line) async throws {
        let startOffset = scroller.contentOffset.y
        var restingOffset = startOffset
        for _ in 1...Self.mostFlings {
            try await fling(scroller, in: window)
            if abs(scroller.contentOffset.y - restingOffset) < 1 {
                return XCTAssertNotEqual(restingOffset, startOffset, accuracy: 1, "A fling moves the note at first.", file: file, line: line)
            }
            restingOffset = scroller.contentOffset.y
        }
        XCTFail("The note still scrolls after \(Self.mostFlings) flings.", file: file, line: line)
    }

    /// One quick stroke up the note's left margin, where no table takes it, and the scroll that follows.
    private func fling(_ scroller: UIScrollView, in window: UIWindow) async throws {
        let frame = scroller.convert(scroller.bounds, to: window), x = frame.minX + 10
        await SynthesizedTouches(window: window).move(paths: [(CGPoint(x: x, y: frame.minY + frame.height * 0.5), CGPoint(x: x, y: frame.minY + frame.height * 0.15))],
                                                      steps: 6, stepSeconds: 0.012, holdSeconds: 0)
        try await waitUntil("the note comes to rest") { !scroller.isTracking && !scroller.isDragging && !scroller.isDecelerating }
    }

    /// The bottom of the note's last line in the text view, nil while TextKit has not laid it out.
    private func lastLineBottom(of textView: MarkdownTextView) -> CGFloat? {
        guard let textLayoutManager = textView.textLayoutManager else { return nil }
        var lastFragment: NSTextLayoutFragment?
        textLayoutManager.enumerateTextLayoutFragments(from: textLayoutManager.documentRange.endLocation, options: [.reverse]) { fragment in
            lastFragment = fragment
            return false
        }
        guard let lastFragment, lastFragment.state == .layoutAvailable else { return nil }
        return lastFragment.layoutFragmentFrame.maxY + textView.textContainerInset.top
    }
}
#endif
