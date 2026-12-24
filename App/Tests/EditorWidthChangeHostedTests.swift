/**
 * File: EditorWidthChangeHostedTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: A note whose width changes (the sidebar, a split, a rotation) shows the row it showed in the very pass that
 *              takes the new width, and still does once the width has settled; and the mark of a jump follows its text.
 *
 * Authors: Bahey Shalash
 * Version: 0.03
 * Date: 24/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class EditorWidthChangeHostedTests: XCTestCase {
    /// Long paragraphs, each row's words telling where it is.
    private static let note = "# Long note\n\n" + (0..<120).map { paragraph in
        (0..<90).map { word in "p\(paragraph)w\(word)" }.joined(separator: " ")
    }.joined(separator: "\n\n")

    private func topWord(of editor: MarkdownTextView) throws -> (paragraph: Int, word: Int) {
        let point = CGPoint(x: editor.textContainerInset.left + 40, y: editor.contentOffset.y + editor.adjustedContentInset.top + 24)
        let position = try XCTUnwrap(editor.closestPosition(to: point))
        let location = editor.offset(from: editor.beginningOfDocument, to: position)
        let text = editor.text as NSString
        let start = text.rangeOfCharacter(from: .whitespacesAndNewlines, options: .backwards, range: NSRange(location: 0, length: location)).upperBound
        let rest = text.substring(from: start)
        let match = try XCTUnwrap(rest.firstMatch(of: /p(\d+)w(\d+)/))
        return (try XCTUnwrap(Int(match.1)), try XCTUnwrap(Int(match.2)))
    }

    private func setWidth(_ width: CGFloat, of hosted: HostedNoteEditor) {
        hosted.window.frame.size.width = width
        hosted.window.layoutIfNeeded()
        hosted.editor.layoutIfNeeded()
    }

    func testTheRowAtTheTopStaysThroughEveryWidth() async throws {
        let hosted = try await HostedNoteEditor.open(Self.note, viewMode: .livePreview, for: self)
        let editor = hosted.editor
        let fullWidth = hosted.window.frame.width
        let target = (Self.note as NSString).range(of: "p60w40")
        hosted.coordinator?.scrollToTop(of: target.location, in: editor)
        try await expectThroughout(seconds: 0.6)
        let before = try topWord(of: editor)
        XCTAssertGreaterThan(before.paragraph, 50)

        // As a sidebar's animation or a divider's drag does: many widths, each drawn. No narrower than an iPhone's half: the
        // column at the side of iPhone Duo's closed display took the note down to 195 points, which no window gives it.
        let barsAtTheSides = hosted.window.safeAreaInsets.left + hosted.window.safeAreaInsets.right
        for width in stride(from: fullWidth, through: max(fullWidth * 0.55, 220 + barsAtTheSides), by: -fullWidth * 0.05) {
            setWidth(width, of: hosted)
            let shown = try topWord(of: editor)
            XCTAssertEqual(shown.paragraph, before.paragraph, "At \(Int(width)) points")
            XCTAssertLessThan(abs(shown.word - before.word), 24, "At \(Int(width)) points: the same row, wrapped differently")
            await Task.yield()
        }
        try await expectThroughout(seconds: 0.8)
        let settled = try topWord(of: editor)
        XCTAssertEqual(settled.paragraph, before.paragraph, "Once the width settled")
        XCTAssertLessThan(abs(settled.word - before.word), 24, "Once the width settled")

        // Back to the first width in one step, as a sidebar closing without animation.
        setWidth(fullWidth, of: hosted)
        XCTAssertEqual(try topWord(of: editor).paragraph, before.paragraph)
        try await expectThroughout(seconds: 0.8)
        XCTAssertEqual(try topWord(of: editor).paragraph, before.paragraph)
    }

    /// Turned back and forth, a note returns to the very row it left, however often (HUNT-1258): each turn read the row at
    /// the top again, after UIKit had moved the view by a few rows, and an iPhone's note went up a paragraph or two a turn.
    func testTurningThereAndBackComesToTheSameRow() async throws {
        let hosted = try await HostedNoteEditor.open(Self.note, viewMode: .livePreview, for: self)
        let editor = hosted.editor, fullWidth = hosted.window.frame.width
        hosted.coordinator?.scrollToTop(of: (Self.note as NSString).range(of: "p30w40").location, in: editor)
        try await expectThroughout(seconds: 0.6)
        setWidth(fullWidth * 0.55, of: hosted)
        try await expectThroughout(seconds: 0.8)
        let narrow = try topWord(of: editor)
        XCTAssertEqual(narrow.paragraph, 30)
        setWidth(fullWidth, of: hosted)
        try await expectThroughout(seconds: 0.8)
        let wide = try topWord(of: editor)

        for turn in 1...3 {
            setWidth(fullWidth * 0.55, of: hosted)
            try await expectThroughout(seconds: 0.8)
            let narrowAgain = try topWord(of: editor)
            XCTAssertEqual([narrowAgain.paragraph, narrowAgain.word], [narrow.paragraph, narrow.word], "Turn \(turn), narrow")
            setWidth(fullWidth, of: hosted)
            try await expectThroughout(seconds: 0.8)
            let wideAgain = try topWord(of: editor)
            XCTAssertEqual([wideAgain.paragraph, wideAgain.word], [wide.paragraph, wide.word], "Turn \(turn), wide")
        }
    }

    /// The fold arrows of a note's headings, each beside its own heading, after a width the note takes while it is in no window,
    /// as it does when iPhone Duo opens. An arrow seen once 200 points above its heading (iPhone Duo simulator, 2026-12-24) was
    /// not brought back by this.
    func testFoldArrowsStandBesideTheirHeadingsAfterAWidthTakenOutsideAWindow() async throws {
        let paragraph = (0..<24).map { word in "word\(word)" }.joined(separator: " ")
        let note = "# Note\n\n" + (0..<12).map { number in "\(paragraph)\n\n## Heading \(number).\n\n" }.joined()
        let hosted = try await HostedNoteEditor.open(note, viewMode: .livePreview, for: self)
        let editor = hosted.editor, container = try XCTUnwrap(editor.superview)
        /// How far each arrow on screen is from its heading. Arrows are used again, so only those shown count.
        func distances() -> [CGFloat] {
            editor.subviews.compactMap { subview -> CGFloat? in
                guard !subview.isHidden, let label = subview.accessibilityLabel, let heading = label.firstRange(of: /Heading \d+\./) else { return nil }
                let range = (editor.text as NSString).range(of: String(label[heading]))
                return (try? hosted.rect(of: range)).map { line in abs(line.midY - subview.frame.midY) }
            }
        }
        func areBesideTheirHeadings() -> Bool { !distances().isEmpty && distances().allSatisfy { distance in distance < 8 } }
        try await waitUntil("the arrows are beside their headings") { areBesideTheirHeadings() }

        let closedWidth = editor.frame.width
        for (outside, inside) in [(1.9, 1.9), (0.6, 0.6), (1.9, 0.9), (0.6, 1)] {
            editor.removeFromSuperview()
            editor.frame.size.width = closedWidth * outside
            editor.layoutIfNeeded()
            // Longer than the editor waits for a width to settle.
            try await expectThroughout(seconds: 0.6)
            container.addSubview(editor)
            editor.frame.size.width = closedWidth * inside
            editor.layoutIfNeeded()
            try await expectThroughout(seconds: 0.8)
            XCTAssertTrue(areBesideTheirHeadings(), "\(outside) times as wide outside a window, then \(inside) times: \(distances())")
        }
    }

    // MARK: The mark of a jump

    func testTheMarkOfAJumpFollowsItsTextAndLeavesByItself() async throws {
        let hosted = try await HostedNoteEditor.open(Self.note, for: self)
        let editor = hosted.editor, clock = HostedControlledClock()
        let range = (Self.note as NSString).range(of: "p0w30")
        let mark = JumpHighlight(range: range, in: editor, color: .systemYellow, clock: clock)
        let first = try XCTUnwrap(mark.marks.first)
        XCTAssertTrue(first.frame.insetBy(dx: 1, dy: 0).intersects(try hosted.rect(of: range)))

        setWidth(hosted.window.frame.width * 0.6, of: hosted)
        mark.follow()
        let moved = try XCTUnwrap(mark.marks.first)
        XCTAssertTrue(moved.frame.insetBy(dx: 1, dy: 0).intersects(try hosted.rect(of: range)), "The mark is on its text where the text now is.")

        try await waitUntil("the mark's time runs") { clock.requestedDurations == [JumpHighlight.shownTime] }
        clock.endSleeps()
        try await waitUntil("the mark has faded out") { mark.marks.isEmpty }
        XCTAssertNil(moved.superview)
    }

    func testAnEditTakesTheMarkAway() async throws {
        let hosted = try await HostedNoteEditor.open(Self.note, for: self)
        let mark = JumpHighlight(range: NSRange(location: 14, length: 4), in: hosted.editor, color: .systemYellow, clock: HostedControlledClock())
        XCTAssertFalse(mark.marks.isEmpty)
        hosted.editor.textStorage.insert(NSAttributedString(string: "x"), at: 0)
        mark.follow()
        XCTAssertTrue(mark.marks.isEmpty)
    }

    /// A search result opened in a note is marked at once, not a quarter of a second later.
    func testAJumpToTextMarksItAsItArrives() async throws {
        let hosted = try await HostedNoteEditor.open(Self.note, for: self)
        let range = (Self.note as NSString).range(of: "p80w10")
        let document = hosted.workspace.document(for: hosted.workspace.layout.activeTab.id)
        document.headingScrollRequest = HeadingScrollRequest(anchor: "", textRange: range)
        try await waitUntil("the text is marked") { hosted.coordinator?.jumpHighlight?.marks.isEmpty == false }
        let mark = try XCTUnwrap(hosted.coordinator?.jumpHighlight?.marks.first)
        XCTAssertTrue(mark.frame.intersects(try hosted.rect(of: range)))
        XCTAssertTrue(hosted.editor.bounds.intersects(mark.frame), "The mark is on screen.")
    }
}
#endif
