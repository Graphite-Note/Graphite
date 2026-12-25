/**
 * File: ReadableColumnLayoutMacTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The Mac note editor keeps its text laid out, and in its place, in a pane whose new width leaves the
 *              readable column as wide as it was, and lays it out anew in a column of another width.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
@testable import GraphiteUI

@MainActor
final class ReadableColumnLayoutMacTests: XCTestCase {
    /// In a scroll view 880 points wide, laid out to its end and scrolled near it.
    private func makeEditor() throws -> (scrollView: NSScrollView, textView: MarkdownMacTextView) {
        let scrollView = MarkdownMacTextView.makeScrollableTextView()
        let textView = try XCTUnwrap(scrollView.documentView as? MarkdownMacTextView)
        textView.readableColumnWidth = MarkdownMacTextView.graphiteReadableColumnWidth
        textView.textContainerInset = CGSize(width: MarkdownMacTextView.minimumHorizontalInset, height: 32)
        // Paragraphs of one to five lines: TextKit's estimate of their heights is far from the real ones.
        textView.string = (0..<400).map { number in String(repeating: "Paragraph \(number) of the note. ", count: 1 + number % 17) }.joined(separator: "\n")
        scrollView.frame = NSRect(x: 0, y: 0, width: 880, height: 600)
        scrollView.layoutSubtreeIfNeeded()
        let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
        textLayoutManager.ensureLayout(for: try XCTUnwrap(textLayoutManager.textContentManager?.documentRange))
        textLayoutManager.textViewportLayoutController.layoutViewport()
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: textView.frame.height - 2_000))
        return (scrollView, textView)
    }

    private func setWidth(_ width: CGFloat, of scrollView: NSScrollView) {
        scrollView.setFrameSize(NSSize(width: width, height: 600))
        scrollView.layoutSubtreeIfNeeded()
        (scrollView.documentView as? NSTextView)?.textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    func testAWiderPaneAroundTheSameColumnKeepsTheTextLaidOutAndInItsPlace() throws {
        let (scrollView, textView) = try makeEditor()
        let height = textView.frame.height, scrollOffset = scrollView.contentView.bounds.minY
        XCTAssertGreaterThan(height, 10_000)
        for width in [CGFloat(940), 880, 1_300, 880] {
            setWidth(width, of: scrollView)
            XCTAssertEqual(try XCTUnwrap(textView.textContainer).size.width, 740, accuracy: 0.01, "The column in a pane of \(width)")
            XCTAssertEqual(textView.textContainerInset.width, (width - 740) / 2, accuracy: 0.5, "The column is in the middle of a pane of \(width)")
            XCTAssertEqual(textView.frame.height, height, accuracy: 1, "The layout is kept in a pane of \(width)")
            XCTAssertEqual(scrollView.contentView.bounds.minY, scrollOffset, accuracy: 1, "The text stays in a pane of \(width)")
        }
    }

    func testTheColumnFollowsAPaneNarrowerThanItAndComesBack() throws {
        let (scrollView, textView) = try makeEditor()
        let container = try XCTUnwrap(textView.textContainer)
        for (width, columnWidth) in [(CGFloat(600), CGFloat(536)), (500, 436), (880, 740)] {
            setWidth(width, of: scrollView)
            XCTAssertEqual(container.size.width, columnWidth, accuracy: 0.01, "The column in a pane of \(width)")
            XCTAssertTrue(container.widthTracksTextView)
        }
        // Without a readable column the text takes the pane.
        textView.readableColumnWidth = nil
        setWidth(900, of: scrollView)
        XCTAssertEqual(container.size.width, 900 - 2 * MarkdownMacTextView.minimumHorizontalInset, accuracy: 0.01)
    }
}
#endif
