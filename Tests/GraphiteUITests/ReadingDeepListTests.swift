/**
 * File: ReadingDeepListTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: A list of many levels keeps its words readable in the reading view where its indentation leaves no room for
 *              them (Textual patch 65).
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

#if os(macOS)
import XCTest
import AppKit
import SwiftUI
import GraphiteCore
@testable import GraphiteUI
@testable import Textual

@MainActor
final class ReadingDeepListTests: XCTestCase {
    private final class LayoutReceiver {
        var layoutCollection: (any TextLayoutCollection)?

        func receive(_ layoutCollection: any TextLayoutCollection) -> Color {
            (layoutCollection as? LiveTextLayoutCollection)?.resolvePlaces()
            self.layoutCollection = layoutCollection
            return .clear
        }
    }

    /// The frame of each text of `markdown`, from the first to the last, laid out `width` wide.
    private func textFrames(of markdown: String, width: CGFloat) throws -> [CGRect] {
        let receiver = LayoutReceiver()
        let readingText = ReadingBlockText.readingText(markdown, colorsEnabled: false, paletteHexByName: [:], usesStrictLineBreaks: false)
        let text = ObsidianMarkdownText(markdown: readingText, root: URL(fileURLWithPath: "/vault", isDirectory: true), textSize: 16,
                                        navigate: { _, _ in }, scrollToHeading: { _ in })
        let hostingView = NSHostingView(rootView: text.overlayTextLayoutCollection { layoutCollection in receiver.receive(layoutCollection) }
            .frame(width: width, alignment: .leading))
        hostingView.frame = CGRect(x: 0, y: 0, width: width, height: 2000)
        hostingView.layoutSubtreeIfNeeded()
        return try XCTUnwrap(receiver.layoutCollection).layouts.map(\.frame)
    }

    private func list(ofLevels levelCount: Int, marker: String, word: String) -> String {
        (0..<levelCount).map { level in String(repeating: "\t", count: level) + marker + " " + word }.joined(separator: "\n")
    }

    /// The indentation of twenty levels is wider than the text of a phone: the words were set letter by letter, and a list
    /// with no width left threw the ones around it out of place.
    func testAListWhoseIndentationLeavesNoRoomKeepsItsWordsWhole() throws {
        for (marker, word) in [("-", "Level"), ("1.", "Level"), ("- [ ]", "Level"), ("-", "مستوى")] {
            let width: CGFloat = 340
            let frames = try textFrames(of: list(ofLevels: 24, marker: marker, word: word), width: width)
            XCTAssertEqual(frames.count, 24, marker)
            let firstFrame = try XCTUnwrap(frames.first)
            for (level, frame) in frames.enumerated() {
                XCTAssertEqual(frame.height, firstFrame.height, accuracy: 0.5, "\(marker) \(word), level \(level + 1): the word is on one line.")
                XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(marker) \(word), level \(level + 1)")
                XCTAssertLessThanOrEqual(frame.maxX, width + 0.5, "\(marker) \(word), level \(level + 1)")
            }
            for (frame, nextFrame) in zip(frames, frames.dropFirst()) {
                XCTAssertGreaterThanOrEqual(nextFrame.minY, frame.maxY - 0.5, "\(marker) \(word): each item is below the one it is in.")
            }
        }
    }

    /// Where there is room, each level is set in from the one before.
    func testAListWithRoomIsSetInLevelByLevel() throws {
        let frames = try textFrames(of: list(ofLevels: 8, marker: "-", word: "Level"), width: 600)
        let steps = zip(frames, frames.dropFirst()).map { frame, nextFrame in nextFrame.minX - frame.minX }
        XCTAssertEqual(steps.count, 7)
        for step in steps { XCTAssertEqual(step, steps[0], accuracy: 0.5) }
        XCTAssertGreaterThan(steps[0], 10)
    }

    /// A footnote stands beside its number, on its first line. The row asks how wide the footnote can get, an offer without
    /// an end, and one of two paragraphs or with a list answered with a place that is no number: the app stopped as soon as
    /// the note was read, exported or printed.
    func testAFootnoteOfSeveralBlocksIsLaidOutBesideItsNumber() throws {
        for text in ["First paragraph.\n\nSecond paragraph.", "A list:\n\n- One\n- Two"] {
            let blocks = ReadingBlocksView(blocks: [.footnotes(id: 0, notes: [RenderedFootnote(number: 1, text: text, embeddedNoteOrdinal: 0)])],
                                           root: URL(fileURLWithPath: "/vault", isDirectory: true), textSize: 16, navigate: { _, _ in },
                                           scrollToHeading: { _ in }, openPDF: { _, _ in }, updateProperties: nil)
            let hostingView = NSHostingView(rootView: blocks.frame(width: 400, alignment: .leading))
            hostingView.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
            hostingView.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hostingView.fittingSize.height, 50, text)
        }
    }
}
#endif
