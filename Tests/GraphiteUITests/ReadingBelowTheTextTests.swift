/**
 * File: ReadingBelowTheTextTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The end of a note with something high in it, as a table or a long piece of code, is the end of its text: the End key,
 *              a click in the scroll bar and a quick drag of it ended on an empty page below the last word.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ReadingBelowTheTextTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
        try await super.tearDown()
    }

    /// The reading view of `note` in a window of its own, laid out.
    private func readingView(of note: String) async throws -> (scrollView: NSScrollView, position: ReadingPosition) {
        let vault = try TemporaryVault.make(prefix: "BelowTheText", files: ["Note.md": note], for: self).root
        let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
        let position = ReadingPosition()
        let preview = MarkdownPreview(source: note, path: try VaultPath("Note.md"), root: vault, index: index, configuration: ReadingConfiguration(),
                                      headingScrollRequest: .constant(nil), handledScrollToken: .constant(nil),
                                      navigate: { _, _ in }, openPDF: { _, _ in }, updateProperties: nil, savedPosition: position)
        let hosting = NSHostingView(rootView: preview.frame(width: 800, height: 700))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = hosting
        window.showInvisibly()
        try await waitUntil("the note is laid out") {
            hosting.layoutSubtreeIfNeeded()
            return position.hasLaidOutBlocks && hosting.firstView(of: NSScrollView.self)?.documentView != nil
        }
        return (try XCTUnwrap(hosting.firstView(of: NSScrollView.self)), position)
    }

    private func endOffset(of scrollView: NSScrollView) -> CGFloat { (scrollView.documentView?.frame.height ?? 0) - scrollView.contentView.bounds.height }

    private func scroll(_ scrollView: NSScrollView, to verticalOffset: CGFloat) {
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: verticalOffset))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Waits until the note's last block stands at the bottom of the view, above the room every note ends with.
    private func waitUntilTheLastWordsAreShown(in scrollView: NSScrollView, _ position: ReadingPosition, _ description: String) async throws {
        try await waitUntil("the last words are shown: \(description)", timeoutSeconds: 20 * SharedRunner.waitScale) {
            scrollView.window?.contentView?.layoutSubtreeIfNeeded()
            guard let lastBlock = position.blockLocations.last?.blockIdentifier, let frame = position.frame(ofBlock: lastBlock) else { return false }
            return abs(frame.maxY + MarkdownPreview.verticalPaddingPoints - 700) < 2 && abs(scrollView.contentView.bounds.minY - self.endOffset(of: scrollView)) < 2
        }
    }

    private static let below = "\n## Below\n\nLast words.\n"
    private static func table(rowCount: Int) -> String {
        "Intro\n\n| Number | Words |\n| ---: | --- |\n" + (1...rowCount).map { row in "| \(row) | some words of row \(row) |\n" }.joined() + below
    }

    func testAJumpToTheEndShowsTheLastWords() async throws {
        let code = "Intro\n\n```\n" + String(repeating: "a line of code\n", count: 400) + "```\n" + Self.below
        for (kind, note) in [("a big table", Self.table(rowCount: 400)), ("a table", Self.table(rowCount: 30)), ("code", code)] {
            let (scrollView, position) = try await readingView(of: note)
            scroll(scrollView, to: endOffset(of: scrollView))
            try await waitUntilTheLastWordsAreShown(in: scrollView, position, kind)
            // The stack knows how high the note is from then on: the page scrolls up the text that ends in it.
            let end = endOffset(of: scrollView)
            // SwiftUI sets the offset it asked for once more in the frame after it, over a scroll made in between: scrolled again then.
            try await waitUntil("the page went up by as much: \(kind)") {
                if abs(scrollView.contentView.bounds.minY - end) < 2 { self.scroll(scrollView, to: end - 300) }
                scrollView.window?.contentView?.layoutSubtreeIfNeeded()
                guard let lastBlock = position.blockLocations.last?.blockIdentifier, let frame = position.frame(ofBlock: lastBlock) else { return false }
                return abs(frame.maxY + MarkdownPreview.verticalPaddingPoints - 1_000) < 2 && abs(self.endOffset(of: scrollView) - end) < 2
            }
        }
    }

    /// The cover and the title above the first block can fill the page too, which must not take the view to the note's end.
    func testAPageWithoutABlockIsBelowTheTextOnlyFarDownOrAtTheEnd() {
        XCTAssertTrue(ReadingBelowTheText.isPast(verticalOffset: 34_543, maximumVerticalOffset: 34_543, height: 700))
        XCTAssertTrue(ReadingBelowTheText.isPast(verticalOffset: 547, maximumVerticalOffset: 547, height: 700))
        XCTAssertTrue(ReadingBelowTheText.isPast(verticalOffset: 31_000, maximumVerticalOffset: 34_543, height: 700))
        XCTAssertFalse(ReadingBelowTheText.isPast(verticalOffset: 300, maximumVerticalOffset: 5_000, height: 700))
        XCTAssertFalse(ReadingBelowTheText.isPast(verticalOffset: 0, maximumVerticalOffset: 0, height: 700))
    }
}
#endif
