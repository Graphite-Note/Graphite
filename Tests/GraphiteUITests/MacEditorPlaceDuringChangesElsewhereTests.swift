/**
 * File: MacEditorPlaceDuringChangesElsewhereTests.swift
 * -----------------------------------------------------
 * Layer: Tests
 * Description: A Mac note editor stays at the passage being read while the note is changed on the other side of a split,
 *              in another window or on another device.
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
final class MacEditorPlaceDuringChangesElsewhereTests: XCTestCase {
    private var fixture: MacMarkdownEditorFixture?

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    /// Lines of several heights, so the places TextKit guesses for lines not laid out are not their places.
    private static let text = (1...120).map { index in
        "## Section \(index)\n\nParagraph \(index) one.\n\n" + String(repeating: "Paragraph \(index) in many words. ", count: index % 7 + 1)
    }.joined(separator: "\n\n")

    private static let longPaste = (1...200).map { index in "Pasted line \(index).\n" }.joined()
    private static let passage = "Paragraph 57 one."

    /// An editor scrolled to the passage.
    private func editorAtPassage() async throws -> MacMarkdownEditorFixture {
        let fixture = try await MacMarkdownEditorFixture(text: Self.text)
        self.fixture = fixture
        fixture.scrollToTop(ofCharacter: (Self.text as NSString).range(of: Self.passage).location)
        try assertPassageIsAtTop(of: fixture)
        return fixture
    }

    /// How far below the view's top the passage is drawn; nil while it is not laid out, as when it is far from the part shown.
    private func distanceBelowTop(in fixture: MacMarkdownEditorFixture) throws -> CGFloat? {
        let textView = fixture.textView
        textView.layoutSubtreeIfNeeded()
        let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
        textLayoutManager.textViewportLayoutController.layoutViewport()
        let contentManager = try XCTUnwrap(textLayoutManager.textContentManager)
        let passageLocation = (textView.string as NSString).range(of: Self.passage).location
        let location = try XCTUnwrap(contentManager.location(contentManager.documentRange.location, offsetBy: passageLocation))
        guard let fragment = textLayoutManager.textLayoutFragment(for: location), fragment.state == .layoutAvailable else { return nil }
        return fragment.layoutFragmentFrame.minY + textView.textContainerOrigin.y - textView.visibleRect.minY
    }

    /// - Parameter allowance: How far it may be from where `editorAtPassage` put it.
    private func assertPassageIsAtTop(of fixture: MacMarkdownEditorFixture, allowance: CGFloat = 1, _ message: String = "",
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        let distance = try XCTUnwrap(try distanceBelowTop(in: fixture), "The passage is not shown. " + message, file: file, line: line)
        XCTAssertEqual(distance, NativeMarkdownEditor.Coordinator.distanceOfTopLine, accuracy: allowance, message, file: file, line: line)
    }

    /// The note as the other view of it has it now, taken in as the pane's update does.
    private func takeIn(_ text: String, in fixture: MacMarkdownEditorFixture) {
        fixture.session.text = text
        fixture.coordinator.replaceText(with: text, in: fixture.textView)
        XCTAssertEqual(fixture.textView.string, text)
    }

    /// Each line typed at the note's start on the other side pushed what is read here down by a line.
    func testLinesTypedAboveInTheOtherViewLeaveThePassageInPlace() async throws {
        let fixture = try await editorAtPassage()
        var text = Self.text
        for line in ["First line.\n", "\n", "## A heading\n", "Another line.\n", "\n"] {
            text = line + text
            takeIn(text, in: fixture)
            try assertPassageIsAtTop(of: fixture, "After “\(line)”")
        }
        text = text.replacingOccurrences(of: "First line.\n", with: "")
        takeIn(text, in: fixture)
        try assertPassageIsAtTop(of: fixture)
    }

    /// A paste above moves the passage out of the part of the note that is laid out.
    func testALongPasteAboveInTheOtherViewLeavesThePassageInPlace() async throws {
        let fixture = try await editorAtPassage()
        takeIn(Self.longPaste + Self.text, in: fixture)
        try assertPassageIsAtTop(of: fixture)
    }

    /// A note behind another tab came back many paragraphs away from where it was read.
    func testANoteChangedBehindAnotherTabComesBackAtThePassage() async throws {
        for changedText in [Self.longPaste + Self.text, "One\n\nTwo\n\nThree\n\n" + Self.text, Self.text + " Typed at the end."] {
            let fixture = try await editorAtPassage()
            fixture.coordinator.suspend(fixture.scrollView)
            fixture.window.contentView = NSView()
            takeIn(changedText, in: fixture)

            fixture.hostScrollViewAgain()
            fixture.coordinator.resume(fixture.scrollView)
            fixture.coordinator.performPendingJumpIfReady(in: fixture.textView)

            // The lines above have the places they were left with until something lays them out.
            let textLayoutManager = try XCTUnwrap(fixture.textView.textLayoutManager)
            textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
            // The line above it, cut by the view's top, may be the one that is put there.
            try assertPassageIsAtTop(of: fixture, allowance: 40, changedText.suffix(20).description)
            fixture.tearDown()
        }
    }
}
#endif
