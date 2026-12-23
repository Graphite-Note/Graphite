/**
 * File: ParagraphsBelowTheScreenHostedTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: On the iPad and the iPhone, typing in a note read to its end leaves the screen where it is, and what TextKit
 *              forgot below is there again on the way down.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
@testable import GraphiteUI

@MainActor
final class ParagraphsBelowTheScreenHostedTests: XCTestCase {
    private static let note = (1...1_500).map { number in
        number % 60 == 0 ? "| a | b |\n| --- | --- |\n| \(number) | c |\n" : "- item \(number) about the inverter and what it does to a signal"
    }.joined(separator: "\n")

    func testTypingInANoteReadToItsEndKeepsTheScreenAndForgetsWhatIsFarBelow() async throws {
        let hosted = try await HostedNoteEditor.open(Self.note, for: self)
        let editor = hosted.editor, coordinator = try XCTUnwrap(hosted.coordinator)
        // The cursor is a few lines below the top of the screen, so that typing there has no reason to scroll.
        let place = (Self.note as NSString).range(of: "- item 40 ").location
        let farBelow = (Self.note as NSString).range(of: "- item 1400 ").location
        editor.beginEditing()
        editor.selectedRange = NSRange(location: (Self.note as NSString).range(of: "- item 45 ").location + 10, length: 0)
        coordinator.scrollToTop(of: place, in: editor)
        try await expectThroughout(seconds: 0.8)
        let millisecondsBefore = typeLetters(in: editor)
        /// Going to a place lays out all the text before it.
        func goToTheEndAndBack() async throws {
            coordinator.scrollToTop(of: editor.text.utf16.count - 1, in: editor)
            try await expectThroughout(seconds: 0.8)
            coordinator.scrollToTop(of: place, in: editor)
        }

        // Typing with every paragraph kept, as it was: the screen's farthest place is unknown, so nothing is forgotten.
        try await goToTheEndAndBack()
        try await expectThroughout(seconds: 1)
        XCTAssertTrue(try isLaidOut(farBelow, in: editor))
        coordinator.styling.paragraphsBelowTheScreen = ParagraphsBelowTheScreen()
        let millisecondsKept = typeLetters(in: editor)
        XCTAssertTrue(try isLaidOut(farBelow, in: editor))

        try await goToTheEndAndBack()
        try await expectThroughout(seconds: 1)
        let shownBefore = try rowTops(in: hosted), offsetBefore = editor.contentOffset.y
        editor.insertText("x")
        XCTAssertFalse(try isLaidOut(farBelow, in: editor))
        editor.layoutIfNeeded()
        try await expectThroughout(seconds: 0.5)
        XCTAssertEqual(editor.contentOffset.y, offsetBefore, accuracy: 1)
        for (before, after) in zip(shownBefore, try rowTops(in: hosted)) { XCTAssertEqual(before, after, accuracy: 1) }
        let millisecondsAfter = typeLetters(in: editor)
        print("GRAPHITE-BENCH scenario=key fresh_ms=\(millisecondsBefore) kept_ms=\(millisecondsKept) forgotten_ms=\(millisecondsAfter)")

        coordinator.scrollToTop(of: farBelow, in: editor)
        try await expectThroughout(seconds: 0.8)
        XCTAssertTrue(try isLaidOut(farBelow, in: editor))
        XCTAssertEqual(editor.text.count, Self.note.count + 1 + 3 * Self.typedLetterCount)
    }

    private static let typedLetterCount = 21

    /// The median time of a key and the layout after it.
    private func typeLetters(in editor: MarkdownTextView) -> Double {
        let milliseconds = (0..<Self.typedLetterCount).map { _ in
            let start = ContinuousClock.now
            editor.insertText("x")
            editor.layoutIfNeeded()
            return start.duration(to: .now) / .milliseconds(1)
        }
        return milliseconds.sorted()[Self.typedLetterCount / 2]
    }

    /// Where the lines of the items below the cursor's are on screen.
    private func rowTops(in hosted: HostedNoteEditor) throws -> [CGFloat] {
        try (41...50).map { number in
            try hosted.rect(of: (hosted.editor.text as NSString).range(of: "item \(number) ")).minY - hosted.editor.contentOffset.y
        }
    }

    private func isLaidOut(_ characterLocation: Int, in editor: MarkdownTextView) throws -> Bool {
        let textLayoutManager = try XCTUnwrap(editor.textLayoutManager)
        let contentManager = try XCTUnwrap(textLayoutManager.textContentManager)
        let location = try XCTUnwrap(contentManager.location(contentManager.documentRange.location, offsetBy: characterLocation))
        return textLayoutManager.textLayoutFragment(for: location)?.state == .layoutAvailable
    }
}
#endif
