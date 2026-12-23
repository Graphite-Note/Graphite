/**
 * File: ReadingViewStartHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: HUNT-349 on the iPad: the release vault's long picture note, paged through in Live Preview and back at
 *              its top, starts its reading view at its top after the switch, when it is reopened and when its tab
 *              comes back by Back.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class ReadingViewStartHostedTests: XCTestCase {
    func testThePictureNotesReadingViewStartsAtItsTopAfterLivePreviewWhenReopenedAndWhenItsTabComesBack() async throws {
        let pass = try await ReleaseVaultPass.open(for: self)
        let path = try VaultPath("Embeds/Pictures in every form.md")
        _ = await pass.workspace.open(path, placement: .currentTab)
        let root: UIView = pass.window
        try await waitUntil("the note's editor is shown") { ReleaseVaultViews.noteTextView(in: root) != nil }
        try await settle(root, seconds: 1)
        for _ in 1...ReleaseVaultPass.maximumPagesPerView {
            let pageScroller = ReleaseVaultScrolling.pageScroller(in: root)
            // On the iPhone an embedded PDF's canvas was once taken for the page (HUNT-1125): the note then stayed where it was.
            XCTAssertTrue(pageScroller is MarkdownTextView, "The note itself is scrolled, not \(pageScroller.map { scroller in Self.sizeDescription(scroller) } ?? "nothing")")
            guard let scroller = pageScroller, let nextOffset = ReleaseVaultScrolling.nextPageOffset(of: scroller) else { break }
            ReleaseVaultScrolling.scroll(scroller, to: nextOffset)
            try await settle(root, seconds: 0.5)
        }
        let scroller = try XCTUnwrap(ReleaseVaultScrolling.pageScroller(in: root))
        ReleaseVaultScrolling.scroll(scroller, to: ReleaseVaultScrolling.topOffset(of: scroller))
        let session = try XCTUnwrap(pass.workspace.markdownSession)
        // What the switch hands to the reading view: an editor that is not at its top here would explain a later start.
        XCTAssertEqual(session.editorSwitchSnapshot?()?.isAtTop, true, "Live Preview is at its top as the note switches: "
            + "\(Self.sizeDescription(scroller)) scrolled to \(scroller.contentOffset.y), its top at \(ReleaseVaultScrolling.topOffset(of: scroller))")
        session.viewMode = .reading
        try await assertReadingViewAtItsTop(pass, root, "after the switch from Live Preview at its top")

        _ = await pass.workspace.open(try VaultPath("Start here.md"), placement: .currentTab)
        try await settle(root, seconds: 1)
        await pass.workspace.goBack()
        try await waitUntil("the picture note is back") { pass.workspace.markdownSession?.path == path }
        try await assertReadingViewAtItsTop(pass, root, "when its tab comes back by Back")

        _ = await pass.workspace.open(try VaultPath("Start here.md"), placement: .currentTab)
        try await settle(root, seconds: 1)
        _ = await pass.workspace.open(path, placement: .currentTab)
        try await waitUntil("the picture note is reopened") { pass.workspace.markdownSession?.path == path }
        try await assertReadingViewAtItsTop(pass, root, "when it is reopened")
    }

    private func assertReadingViewAtItsTop(_ pass: ReleaseVaultPass, _ root: UIView, _ when: String,
                                           file: StaticString = #filePath, line: UInt = #line) async throws {
        let session = try XCTUnwrap(pass.workspace.markdownSession, file: file, line: line)
        if session.viewMode != .reading { session.viewMode = .reading }
        try await waitUntil("the reading view laid out its blocks \(when)") { session.readingPosition.hasLaidOutBlocks }
        try await settle(root, seconds: 2)
        let place = placeDescription(of: session.readingPosition, in: root)
        XCTAssertLessThan(session.readingPosition.topLocation() ?? 0, 200, "The reading view starts at the note's top \(when). \(place)", file: file, line: line)
        // The page itself, whatever the place read from its blocks says.
        let scroller = try XCTUnwrap(ReleaseVaultScrolling.pageScroller(in: root), file: file, line: line)
        XCTAssertLessThan(scroller.contentOffset.y - ReleaseVaultScrolling.topOffset(of: scroller), 50,
                          "The reading view is scrolled to its top \(when). \(place)", file: file, line: line)
    }

    /// How far the page is scrolled, and the frame of each block the view tells its place from, by where the block starts
    /// in the note. A page at its top with a block above its content's top tells of a wrong frame, not of a scroll.
    private func placeDescription(of position: ReadingPosition, in root: UIView) -> String {
        let scrolledDistance = ReleaseVaultScrolling.pageScroller(in: root).map { scroller in scroller.contentOffset.y - ReleaseVaultScrolling.topOffset(of: scroller) }
        let blockFrames = position.blockLocations.compactMap { location in
            position.frame(ofBlock: location.blockIdentifier).map { frame in "\(location.noteOffset): \(Int(frame.minY)) to \(Int(frame.maxY))" }
        }
        return "Page scrolled by \(scrolledDistance.map { distance in "\(Int(distance))" } ?? "none"), offset read \(Int(position.shownVerticalOffset)), "
            + "visible top \(Int(position.visibleTop)), blocks [\(blockFrames.joined(separator: ", "))]"
    }

    private static func sizeDescription(_ scroller: UIScrollView) -> String {
        "\(type(of: scroller)) \(Int(scroller.bounds.width)) by \(Int(scroller.bounds.height))"
    }

    private func settle(_ root: UIView, seconds: Double) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        try await waitUntil("the window settled") {
            root.layoutIfNeeded()
            return Date.now >= end
        }
    }
}
#endif
