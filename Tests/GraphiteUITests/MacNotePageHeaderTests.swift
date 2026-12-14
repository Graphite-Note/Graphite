/**
 * File: MacNotePageHeaderTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The Mac's Live Preview draws a note's cover and icon above its title, as the iPhone and the iPad do, and
 *              puts the title and the text below them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class MacNotePageHeaderTests: XCTestCase {
    private let noteWithCoverAndIcon = "---\nbanner: \"[[cover.png]]\"\nicon: 🌍\n---\nThe note's first line.\n"
    private let titleFont = NSFont.systemFont(ofSize: 28, weight: .semibold)

    private func additions() -> NoteAdditionActions {
        NoteAdditionActions(addEmoji: {}, addCover: { _ in }, removeCover: {}, addDetails: {})
    }

    func testTheTitleAndTheTextStartBelowTheHeaderAndComeBackWhenItGoes() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "Text.")
        defer { fixture.tearDown() }
        let textView = fixture.textView
        textView.inlineTitle = ("Note", titleFont, .labelColor)
        let title = try XCTUnwrap(textView.inlineTitleLabel)
        let titleTopWithoutHeader = title.frame.minY
        let insetWithoutHeader = textView.textContainerInset.height

        textView.pageLookHeader = NSView()
        textView.pageLookHeaderHeight = 200

        XCTAssertEqual(textView.pageLookHeader?.frame, NSRect(x: 0, y: 0, width: textView.frame.width, height: 200))
        XCTAssertEqual(title.frame.minY, 200 + MarkdownMacTextView.pageHeaderSpacing)
        XCTAssertEqual(textView.textContainerInset.height, insetWithoutHeader - titleTopWithoutHeader + 200 + MarkdownMacTextView.pageHeaderSpacing,
                       accuracy: 0.5, "the text keeps its distance below the title")

        textView.pageLookHeader = nil
        XCTAssertEqual(title.frame.minY, titleTopWithoutHeader)
        XCTAssertEqual(textView.textContainerInset.height, insetWithoutHeader, accuracy: 0.5)
    }

    func testANoteWithoutATitleStartsItsTextBelowTheHeader() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "Text.")
        defer { fixture.tearDown() }
        fixture.textView.pageLookHeader = NSView()
        fixture.textView.pageLookHeaderHeight = 120
        XCTAssertEqual(fixture.textView.textContainerInset.height, 120 + MarkdownMacTextView.pageHeaderSpacing)
    }

    /// AppKit's inset is the same below the text: the room below the last line gives back what the header added.
    func testTheRoomBelowTheTextLeavesOutWhatTheHeaderAdds() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "Text.")
        defer { fixture.tearDown() }
        let roomWithoutHeader = fixture.textView.roomBelowText
        fixture.textView.pageLookHeader = NSView()
        fixture.textView.pageLookHeaderHeight = 100
        XCTAssertEqual(fixture.textView.roomBelowText, roomWithoutHeader - 100 - MarkdownMacTextView.pageHeaderSpacing, accuracy: 0.5)
    }

    func testANoteWithACoverAndAnIconDrawsThemInLivePreviewAndNotInSourceMode() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: noteWithCoverAndIcon)
        defer { fixture.tearDown() }
        fixture.session.viewMode = .livePreview
        fixture.coordinator.updatePageHeader(of: fixture.textView, additions: additions())
        XCTAssertTrue(fixture.textView.pageLookHeader is NotePageHeaderMacHost)

        try await waitUntil("the header reports its height", timeoutSeconds: 5) { fixture.textView.pageLookHeaderHeight > 0 }
        let coverHeight = ReadingCoverView.expandedHeight(forViewHeight: fixture.scrollView.contentView.bounds.height)
        XCTAssertGreaterThan(fixture.textView.pageLookHeaderHeight, coverHeight, "the icon reaches below the cover")
        XCTAssertGreaterThan(fixture.textView.textContainerInset.height, coverHeight)

        fixture.session.viewMode = .source
        try await waitUntil("Source mode draws no header", timeoutSeconds: 5) { fixture.textView.pageLookHeaderHeight == 0 }
        XCTAssertEqual(fixture.textView.textContainerInset.height, 32, accuracy: 0.5)
    }

    func testANoteWithNeitherDrawsNothingAndNoActionsRemoveTheHeader() async throws {
        let fixture = try await MacMarkdownEditorFixture(text: "---\ntags: [course]\n---\nText.\n")
        defer { fixture.tearDown() }
        fixture.session.viewMode = .livePreview
        fixture.coordinator.updatePageHeader(of: fixture.textView, additions: additions())
        let host = try XCTUnwrap(fixture.textView.pageLookHeader)
        XCTAssertEqual(fixture.textView.pageLookHeaderHeight, 0)

        fixture.coordinator.updatePageHeader(of: fixture.textView, additions: nil)
        XCTAssertNil(fixture.textView.pageLookHeader)
        XCTAssertNil(host.superview)
    }
}
#endif
