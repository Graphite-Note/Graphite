/**
 * File: ReadingViewStartingPlaceTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: The reading view of a long note starts at the line the editor was at when the note switched to reading, stays
 *              there while text is added above it, and a link to a heading of the note goes there.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 01/01/2027
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// Switching a long note from writing to reading left the reading view somewhere else than
/// the editor was (reported 2026-11-10: "switching between views teleports us"): the lazy
/// stack puts a row it has not built by its estimate of the rows before it, and revises the
/// estimate as they are built, so one scroll to the row does not end at the row.
@MainActor
final class ReadingViewStartingPlaceTests: XCTestCase {
    private var windows: [NSWindow] = []
    private static let windowSize = CGSize(width: 834, height: 1_210)

    override func tearDown() async throws {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
        try await super.tearDown()
    }

    private struct SettledPlace {
        /// The frame of the block holding the character, in the view's coordinates; nil when the lazy stack does not hold it.
        let blockFrame: CGRect?
        let visibleTop: CGFloat
        /// How far down its block the character is, from 0 to 1, as the view places it.
        let fractionDown: Double
        /// The character the view says is at its top, which the editor starts at on the way back.
        let topLocation: Int
    }

    /// Shows the note's reading view starting at a character, and returns where it is once
    /// the view has settled.
    private func settledPlace(of noteLocation: Int, in note: String, vault: URL) async throws -> SettledPlace {
        let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index-\(noteLocation).sqlite"))
        let position = ReadingPosition()
        var startingLocation: Int? = noteLocation
        let preview = MarkdownPreview(source: note, path: try VaultPath("Note.md"), root: vault, index: index, configuration: ReadingConfiguration(),
                                      headingScrollRequest: .constant(nil), handledScrollToken: .constant(nil),
                                      navigate: { _, _ in }, openPDF: { _, _ in }, updateProperties: nil, savedPosition: position,
                                      takeStart: {
                                          defer { startingLocation = nil }
                                          return startingLocation.map(NoteViewStart.location)
                                      })
        let hosting = NSHostingView(rootView: preview.frame(width: Self.windowSize.width, height: Self.windowSize.height))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.windowSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = hosting
        window.showInvisibly()
        try await waitUntil("the reading view took its starting place") {
            window.contentView?.layoutSubtreeIfNeeded()
            return startingLocation == nil && position.hasLaidOutBlocks
        }
        // The view settles: the rows above the place are built and measured, and the scroll follows. It has settled when
        // the place has not moved for a second; a fixed 2 s was too short on a shared CI runner, which failed every run.
        var lastPlace: [Double] = []
        var unchangedSince = ContinuousClock.now
        try await waitUntil("the reading view settled", timeoutSeconds: 30 * SharedRunner.waitScale) {
            window.contentView?.layoutSubtreeIfNeeded()
            let blockTop = position.block(containing: noteLocation).flatMap { block in position.frame(ofBlock: block.identifier)?.minY }
            let place = [Double(position.visibleTop), Double(blockTop ?? .infinity), Double(position.topLocation() ?? -1)]
            if place != lastPlace {
                lastPlace = place
                unchangedSince = .now
            }
            return unchangedSince.duration(to: .now) >= .seconds(1)
        }
        let block = try XCTUnwrap(position.block(containing: noteLocation))
        return SettledPlace(blockFrame: position.frame(ofBlock: block.identifier), visibleTop: position.visibleTop,
                            fractionDown: block.fractionDown, topLocation: position.topLocation() ?? 0)
    }

    func testALongNoteSwitchedToReadingStartsAtTheLineTheEditorWasAt() async throws {
        let vault = try TemporaryVault.make(prefix: "ReadingStart", for: self).root
        let note = PerformanceBenchmarkTests.longLectureNote(sectionCount: 40)
        try Data(note.utf8).write(to: vault.appendingPathComponent("Note.md"))
        let source = note as NSString
        for fraction in [0.25, 0.5, 0.75, 0.95] {
            // The start of a line that far down the note.
            let lineStart = source.lineRange(for: NSRange(location: Int(Double(source.length) * fraction), length: 0)).location
            let place = try await settledPlace(of: lineStart, in: note, vault: vault)
            let blockFrame = try XCTUnwrap(place.blockFrame, "\(fraction): the block holding the line is laid out, so it is on or near the screen")
            XCTAssertEqual(blockFrame.minY, place.visibleTop - place.fractionDown * blockFrame.height, accuracy: 2,
                           "\(fraction): the line is at the top of the view: its block starts as far above the top as the line is down the block")
            // What the view says is at its top is where the editor starts when the note switches back.
            let between = source.substring(with: NSRange(location: min(place.topLocation, lineStart), length: abs(place.topLocation - lineStart)))
            XCTAssertLessThanOrEqual(between.filter { character in character == "\n" }.count, 1, "\(fraction): the view tells the editor the same line, within one")
        }
    }

    /// Shows the note's reading view, kept build and all, as a tab that comes to the front does.
    private func showTab(of note: String, vault: URL, index: VaultIndex, cache: ReadingBlocksCache, position: ReadingPosition) throws -> NSWindow {
        let preview = MarkdownPreview(source: note, path: try VaultPath("Note.md"), root: vault, index: index, configuration: ReadingConfiguration(),
                                      headingScrollRequest: .constant(nil), handledScrollToken: .constant(nil), navigate: { _, _ in },
                                      openPDF: { _, _ in }, updateProperties: nil, blocksCache: cache, savedPosition: position)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.windowSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = NSHostingView(rootView: preview.frame(width: Self.windowSize.width, height: Self.windowSize.height))
        window.showInvisibly()
        return window
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { subview in self.scrollView(in: subview) }.first
    }

    /// The place left once it has not changed for half a second.
    private func settledPlaceLeft(in window: NSWindow, position: ReadingPosition, where isThere: @escaping (ReadingPlaceLeft) -> Bool) async throws -> ReadingPlaceLeft {
        var lastPlace: ReadingPlaceLeft?
        var unchangedSince = ContinuousClock.now
        try await waitUntil("the reading view settled", timeoutSeconds: 30 * SharedRunner.waitScale) {
            window.contentView?.layoutSubtreeIfNeeded()
            if position.placeLeft != lastPlace {
                lastPlace = position.placeLeft
                unchangedSince = .now
            }
            guard let lastPlace, position.comeback == nil, isThere(lastPlace) else { return false }
            return unchangedSince.duration(to: .now) >= .milliseconds(500)
        }
        return try XCTUnwrap(lastPlace)
    }

    /// A tab left and shown again came back as far down as it was, which was other text: the stack made anew estimates the
    /// blocks above anew (HUNT-1197).
    func testANoteComesBackAtTheTextItWasLeftAt() async throws {
        let vault = try TemporaryVault.make(prefix: "ReadingComesBack", for: self).root
        let note = PerformanceBenchmarkTests.longLectureNote(sectionCount: 40)
        try Data(note.utf8).write(to: vault.appendingPathComponent("Note.md"))
        let index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
        let cache = ReadingBlocksCache(), position = ReadingPosition()
        for depth in [0.3, 0.6, 0.9] {
            let window = try showTab(of: note, vault: vault, index: index, cache: cache, position: position)
            _ = try await settledPlaceLeft(in: window, position: position) { _ in true }
            let scrollView = try XCTUnwrap(window.contentView.flatMap { content in self.scrollView(in: content) })
            let formerPlace = position.placeLeft
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: (scrollView.documentView?.frame.height ?? 0) * depth))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            let left = try await settledPlaceLeft(in: window, position: position) { place in place != formerPlace }
            window.contentView = nil
            window.orderOut(nil)

            let windowAgain = try showTab(of: note, vault: vault, index: index, cache: cache, position: position)
            try await waitUntil("the note came back") {
                windowAgain.contentView?.layoutSubtreeIfNeeded()
                return position.frame(ofBlock: left.blockIdentifier) != nil && position.comeback == nil
            }
            let cameBack = try await settledPlaceLeft(in: windowAgain, position: position) { _ in true }
            XCTAssertEqual(cameBack.blockIdentifier, left.blockIdentifier, "\(depth): the same block is at the top")
            XCTAssertEqual(cameBack.distanceBelowTop, left.distanceBelowTop, accuracy: 1, "\(depth): and stands as it did")
            windowAgain.contentView = nil
            windowAgain.orderOut(nil)
        }
    }

    @Observable
    final class Jumps {
        var request: HeadingScrollRequest?
    }

    private struct JumpingPreview: View {
        @Bindable var jumps: Jumps
        @State private var handledToken: UUID?
        let source: String
        let path: VaultPath
        let root: URL
        let index: VaultIndex
        let position: ReadingPosition

        var body: some View {
            MarkdownPreview(source: source, path: path, root: root, index: index, configuration: ReadingConfiguration(),
                            headingScrollRequest: $jumps.request, handledScrollToken: $handledToken, navigate: { _, _ in },
                            openPDF: { _, _ in }, updateProperties: nil, savedPosition: position)
        }
    }

    /// A jump from far off begins close to the heading (`ReadingJumpApproach`); down the note, up it and to a heading near
    /// by, it ends with the heading at the top and stays there.
    func testAJumpDownAndUpALongNoteEndsAtTheHeading() async throws {
        let vault = try TemporaryVault.make(prefix: "ReadingJump", for: self).root
        let note = (0..<120).map { section in
            "## Section \(section)\n\nNotes for section \(section). This paragraph gives the reading view enough text to scroll over.\n\n"
        }.joined()
        let jumps = Jumps(), position = ReadingPosition()
        let preview = JumpingPreview(jumps: jumps, source: note, path: try VaultPath("Note.md"), root: vault,
                                     index: try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite")), position: position)
        let hosting = NSHostingView(rootView: preview.frame(width: Self.windowSize.width, height: Self.windowSize.height))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.windowSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = hosting
        window.showInvisibly()
        try await waitUntil("the note is laid out") {
            window.contentView?.layoutSubtreeIfNeeded()
            return position.hasLaidOutBlocks
        }
        for section in [90, 10, 12] {
            let location = (note as NSString).range(of: "## Section \(section)\n").location
            jumps.request = HeadingScrollRequest(anchor: NotePreviewDocument.anchor(forHeading: "Section \(section)"))
            var arrivedAt: ContinuousClock.Instant?
            try await waitUntil("section \(section) came to the top and stayed for a second", timeoutSeconds: 30 * SharedRunner.waitScale) {
                window.contentView?.layoutSubtreeIfNeeded()
                guard position.topLocation() == location else { arrivedAt = nil; return false }
                let arrival = arrivedAt ?? .now
                arrivedAt = arrival
                return arrival.duration(to: .now) >= .seconds(1)
            }
        }
    }

    /// After the jump to the starting row, 26,073 points down the long note, the scroll view reported again with its old
    /// offset of 0 in the same layout as the content's new top: the place was read as the note's top, and the editor
    /// went back to the first line (this test's long note failed so in the full suite). Each step is one turn of the
    /// main thread, in which SwiftUI reports one layout.
    func testThePlaceFollowsTheContentWhenTheScrollViewReportsAnOldOffset() async {
        let position = ReadingPosition()
        func layout(offset: CGFloat? = nil, topInset: CGFloat = 0, contentTop: CGFloat? = nil) async {
            if let offset { position.recordShownVerticalOffset(offset, topInset: topInset) }
            if let contentTop { position.recordContentTop(contentTop) }
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
        await layout(offset: 0, contentTop: 0)
        XCTAssertEqual(position.visibleTop, 0)

        await layout(offset: 0, contentTop: -26_073)
        XCTAssertEqual(position.visibleTop, 0, "An offset that did not change says nothing of the visible top")
        XCTAssertEqual(position.shownVerticalOffset, 26_073, "The view is scrolled as far as the content moved")

        await layout(contentTop: -26_100)
        XCTAssertEqual(position.shownVerticalOffset, 26_100, "No report of the offset at all")

        await layout(offset: 30_000, contentTop: -30_000)
        XCTAssertEqual(position.visibleTop, 0)
        XCTAssertEqual(position.shownVerticalOffset, 30_000)
        await layout(offset: 0, contentTop: 0)
        XCTAssertEqual(position.shownVerticalOffset, 0)

        // A bar comes over the top while the view is scrolled: the content's top at rest moves with the inset.
        await layout(offset: 1_000, contentTop: -1_000)
        await layout(offset: 1_000, topInset: 100, contentTop: -900)
        XCTAssertEqual(position.visibleTop, 100, "Under the bar")
        XCTAssertEqual(position.shownVerticalOffset, 1_000)
        await layout(contentTop: -1_400)
        XCTAssertEqual(position.shownVerticalOffset, 1_500)

        // A view that starts under a bar.
        let underBar = ReadingPosition()
        underBar.recordShownVerticalOffset(0, topInset: 100)
        underBar.recordContentTop(100)
        XCTAssertEqual(underBar.visibleTop, 100)
        XCTAssertEqual(underBar.shownVerticalOffset, 0)
    }

    /// A jump to a heading scrolled over the whole way there, and built every row it passed. From far off it begins a
    /// screen away, on the side the view comes from; near by it scrolls from where the view is.
    func testAJumpFromFarOffBeginsNearTheHeading() {
        let position = ReadingPosition()
        XCTAssertNil(position.approach(toBlock: "last"), "Nothing is laid out yet")
        position.blockLocations = ["first", "second", "middle", "last"].enumerated().map { index, identifier in
            ReadingBlockLocation(blockIdentifier: identifier, noteOffset: index * 1_000, lineNoteOffsets: [])
        }
        position.visibleHeight = 800
        position.record(CGRect(x: 0, y: 0, width: 300, height: 40), ofBlock: "first")
        position.record(CGRect(x: 0, y: 1_200, width: 300, height: 40), ofBlock: "second")
        XCTAssertNil(position.approach(toBlock: "second"), "A screen and a half away")
        XCTAssertEqual(position.approach(toBlock: "last"), .fromAbove)
        XCTAssertNil(position.approach(toBlock: "of another note"))

        position.record(CGRect(x: 0, y: 5_000, width: 300, height: 40), ofBlock: "last")
        XCTAssertEqual(position.approach(toBlock: "last"), .fromAbove, "Laid out, but six screens down")

        // The stack let the second row go without a word, and scrolled on: its frame is from where the view was.
        for step in 1...4 {
            position.record(CGRect(x: 0, y: -CGFloat(step) * 3_000, width: 300, height: 40), ofBlock: "first")
            position.record(CGRect(x: 0, y: 5_000 - CGFloat(step) * 1_000, width: 300, height: 40), ofBlock: "last")
        }
        XCTAssertNotNil(position.approach(toBlock: "second"))

        // Down the note, with the first rows let go.
        position.forget("first")
        position.forget("second")
        position.verticalOffset = 9_000
        position.record(CGRect(x: 0, y: 0, width: 300, height: 700), ofBlock: "last")
        XCTAssertEqual(position.approach(toBlock: "first"), .fromBelow)
        XCTAssertEqual(position.approach(toBlock: "middle"), .fromBelow)
    }

    /// A nested list of one item is as tall as its item's text, and its baseline is the bullet's. Which of the two told
    /// where the line is came down to chance, and a switch of view at such a line moved the text by 3.7 points (HUNT-1248).
    /// The numbers are those of `- Two` with `- Nested` under it, laid out at 17 points.
    func testTheTextOfAListOfOneItemTellsWhereItsLineIs() throws {
        for attempt in 1...20 {
            let position = ReadingPosition()
            position.blockLocations = [ReadingBlockLocation(blockIdentifier: "text", noteOffset: 0, lineNoteOffsets: [0, 20], isText: true)]
            position.record(CGRect(x: 0, y: 0, width: 300, height: 69), ofBlock: "text")
            let list = CGRect(x: 34, y: 48.25, width: 89, height: 20), text = CGRect(x: 68, y: 48.25, width: 55, height: 20)
            for (identity, frame, baseline) in [(6, list, CGFloat(60)), (8, text, 64.25)] {
                position.record(frame, drawsLinesOfText: true, ofPart: identity, startingAtLine: 2, inBlock: "text")
                position.recordFirstBaseline(baseline, ofPart: identity, startingAtLine: 2, inBlock: "text")
            }
            let span = try XCTUnwrap(position.shownSpans().first { span in span.location == 20 })
            XCTAssertEqual(span.top + (try XCTUnwrap(span.firstBaseline)), 64.25, accuracy: 0.01, "The text's own line, attempt \(attempt)")
        }
    }

    /// A paragraph reports where it is drawn only when that changes, and text added above its block does not change it: the
    /// paragraph kept the place it had in the note before (HUNT-1842).
    func testAParagraphOfABlockThatMovedInTheNoteIsFoundWhereItIsNow() throws {
        let position = ReadingPosition()
        position.blockLocations = [ReadingBlockLocation(blockIdentifier: "text", noteOffset: 100, lineNoteOffsets: [100, 120], isText: true)]
        position.record(CGRect(x: 0, y: 0, width: 300, height: 60), ofBlock: "text")
        for (line, top) in [(1, CGFloat(0)), (2, 30)] {
            position.record(CGRect(x: 0, y: top, width: 300, height: 20), drawsLinesOfText: true, ofPart: line, startingAtLine: line, inBlock: "text")
        }
        XCTAssertEqual(position.shownSpans().map(\.location), [100, 120])

        position.blockLocations = [ReadingBlockLocation(blockIdentifier: "text", noteOffset: 116, lineNoteOffsets: [116, 136], isText: true)]
        XCTAssertEqual(position.shownSpans().map(\.location), [116, 136])
        // The block's last line is deleted, and its part has not said so yet.
        position.blockLocations = [ReadingBlockLocation(blockIdentifier: "text", noteOffset: 116, lineNoteOffsets: [116], isText: true)]
        XCTAssertEqual(position.shownSpans().map(\.location), [116])
        // A run of Markdown whose parts are gone is told of as a whole.
        for line in 1...2 { position.record(nil, drawsLinesOfText: true, ofPart: line, startingAtLine: line, inBlock: "text") }
        XCTAssertEqual(position.shownSpans().map(\.bottom), [60])
    }

    /// With Reduce Motion a jump to the next heading and back shows the first heading at the very place it had. The stack
    /// had let its row go and kept the view, whose unchanged frame is reported no second time: the note's place was the
    /// paragraph under the heading (HUNT-1191).
    func testABlockLetGoAndShownAgainWithoutAReportIsWhereItWas() {
        let position = ReadingPosition()
        position.blockLocations = [("first", 0), ("heading", 100), ("text", 120)].map { identifier, noteOffset in
            ReadingBlockLocation(blockIdentifier: identifier, noteOffset: noteOffset, lineNoteOffsets: [])
        }
        position.shownVerticalOffset = 900
        let heading = CGRect(x: 0, y: 0, width: 300, height: 40), text = CGRect(x: 0, y: 40, width: 300, height: 80)
        position.record(heading, roomAbove: 12, ofBlock: "heading")
        position.record(text, ofBlock: "text")
        XCTAssertEqual(position.topLocation(), 100)

        position.forget("heading")
        XCTAssertNil(position.frame(ofBlock: "heading"), "A block let go is not on screen.")
        position.takeBack("heading")
        XCTAssertEqual(position.frame(ofBlock: "heading"), heading)
        XCTAssertEqual(position.topLocation(), 100)
        XCTAssertEqual(position.shownSpans().first { span in span.location == 100 }?.top, 12, "Its text, below the room above it.")

        // Its own report wins, whether it comes before or after the block is said to be shown again.
        position.forget("heading")
        position.record(text, ofBlock: "heading")
        position.takeBack("heading")
        XCTAssertEqual(position.frame(ofBlock: "heading"), text)
    }

    /// As a picture took its height above the text, the view scrolled from 2,721 back to 2,708, and the last offset was
    /// reported a turn after the content's top: the view took its top to be 13 points lower than it is, and the switch to
    /// Live Preview showed the text 13 points higher (HUNT-452).
    func testAnOffsetReportedATurnLateDoesNotMoveTheVisibleTop() async {
        let position = ReadingPosition()
        func nextTurn() async { await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } } }
        position.recordShownVerticalOffset(2_708.5, topInset: 0)
        position.recordContentTop(-2_708.5)
        await nextTurn()

        position.recordContentTop(-2_721)
        position.recordShownVerticalOffset(2_721, topInset: 0)
        position.recordContentTop(-2_708)
        await nextTurn()
        position.recordShownVerticalOffset(2_708, topInset: 0)
        XCTAssertEqual(position.visibleTop, 0)
        XCTAssertEqual(position.shownVerticalOffset, 2_708)
        await nextTurn()

        // The other order: the content's top a turn after the offset.
        position.recordContentTop(-2_800)
        position.recordShownVerticalOffset(2_813, topInset: 0)
        await nextTurn()
        position.recordContentTop(-2_813)
        XCTAssertEqual(position.visibleTop, 0)
        XCTAssertEqual(position.shownVerticalOffset, 2_813)

        // A bar over the top is learnt as before, and a scroll under it changes nothing.
        await nextTurn()
        position.recordShownVerticalOffset(2_813, topInset: 100)
        position.recordContentTop(-2_713)
        await nextTurn()
        position.recordContentTop(-2_900)
        await nextTurn()
        position.recordShownVerticalOffset(3_000, topInset: 100)
        XCTAssertEqual(position.visibleTop, 100)
    }

    private static let paragraphs = (0..<80).map { number in "Paragraph \(number) of the note.\n\n" }.joined()

    /// The note in a window of its own, in the reading view of its tab.
    private func showReadingPane(of note: String) async throws -> (window: NSWindow, session: MarkdownSession, position: ReadingPosition) {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let vault = try TemporaryVault.make(prefix: "ReadingHeadingLink", files: ["Note.md": note], for: self).root
        let workspace = device.makeWorkspace()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = try VaultIndex(databaseURL: vault.appendingPathComponent("index.sqlite"))
        await workspace.open(try VaultPath("Note.md"), placement: .currentTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .reading
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = NSHostingView(rootView: WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in },
                                                                    showQuickSwitcher: {}))
        window.showInvisibly()
        let position = session.readingPosition
        try await waitUntil("the note is shown") {
            window.contentView?.layoutSubtreeIfNeeded()
            return position.hasLaidOutBlocks
        }
        return (window, session, position)
    }

    private func readingScrollView(in window: NSWindow) throws -> NSScrollView {
        try XCTUnwrap(window.contentView?.hitTest(NSPoint(x: 300, y: 300))?.enclosingScrollView)
    }

    /// Clicks the link the block at `location` begins with, once the block is on screen, and returns where.
    @discardableResult
    private func clickLink(at location: Int, in window: NSWindow, _ position: ReadingPosition) async throws -> CGPoint {
        let view = try XCTUnwrap(window.contentView)
        func linkFrame() -> CGRect? {
            position.block(containing: location).flatMap { block in position.frame(ofBlock: block.identifier) }
        }
        try await waitUntil("the link is on screen") {
            view.layoutSubtreeIfNeeded()
            return linkFrame().map { frame in (0..<view.bounds.height - 40).contains(frame.minY) } == true
        }
        let frame = try XCTUnwrap(linkFrame())
        // The frame is one in the reading view, which is below the tabs.
        let scrollView = try readingScrollView(in: window)
        let readingArea = scrollView.convert(scrollView.bounds, to: nil)
        let place = CGPoint(x: readingArea.minX + frame.minX + 20, y: readingArea.maxY - frame.minY - 10)
        try click(place, in: window)
        return place
    }

    private func click(_ place: CGPoint, in window: NSWindow) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
    }

    private func waitUntilAtTheTop(_ location: Int, in window: NSWindow, _ position: ReadingPosition) async throws {
        try await waitUntil("the heading is at the top") {
            window.contentView?.layoutSubtreeIfNeeded()
            return position.topLocation().map { topLocation in abs(topLocation - location) < 40 } == true
        }
    }

    /// Waits until the view has not scrolled for a second.
    private func waitUntilTheViewStandsStill(in window: NSWindow, _ position: ReadingPosition, noteOffset: @escaping (CGFloat) -> Void = { _ in }) async throws {
        var lastOffset: CGFloat = 0
        var unchangedSince = ContinuousClock.now
        try await waitUntil("the view stands still", timeoutSeconds: 30 * SharedRunner.waitScale) {
            window.contentView?.layoutSubtreeIfNeeded()
            let offset = position.shownVerticalOffset
            noteOffset(offset)
            if offset != lastOffset {
                lastOffset = offset
                unchangedSince = .now
            }
            return unchangedSince.duration(to: .now) >= .seconds(1)
        }
    }

    /// Scrolls the note's reading view to its middle until the text at the top begins with `start`, adds `lines` in
    /// `place` as another place of the note does, and answers how far the text that was in sight moved.
    private func movementOfTheTextInSight(of note: String, startingWith start: String, adding lines: [String], after place: String) async throws -> Double {
        let (window, session, position) = try await showReadingPane(of: note)
        try await waitUntilTheViewStandsStill(in: window, position)
        let scrollView = try readingScrollView(in: window)
        let middle = (scrollView.documentView?.frame.height ?? 0) / 2
        var spanInSight: NoteViewSpan?
        for step in 0..<8 where spanInSight == nil {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: middle + CGFloat(step) * 20))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            try await waitUntilTheViewStandsStill(in: window, position)
            let first = try XCTUnwrap(position.shownSpans().filter { span in span.top > 0 }.min { first, second in first.top < second.top })
            if (note as NSString).substring(from: first.location).hasPrefix(start) { spanInSight = first }
        }
        let textInSight = try XCTUnwrap(spanInSight, "No text at the top starts with \(start).")
        XCTAssertGreaterThan(position.shownVerticalOffset, 1000)

        let visibleTop = position.visibleTop
        var lengthAdded = 0
        for line in lines {
            let text = session.text as NSString
            let location = NSMaxRange(text.range(of: place)) + lengthAdded
            session.takeTextMadeElsewhere(text.replacingCharacters(in: NSRange(location: location, length: 0), with: line))
            lengthAdded += line.utf16.count
            // The reading view shows the line, and has settled.
            try await waitUntil("the text in sight is laid out again") {
                window.contentView?.layoutSubtreeIfNeeded()
                return position.shownSpans().contains { span in span.location == textInSight.location + lengthAdded }
            }
            try await waitUntilTheViewStandsStill(in: window, position)
        }
        XCTAssertEqual(position.visibleTop, visibleTop, accuracy: 0.5, "What the places are measured from.")
        let span = try XCTUnwrap(position.shownSpans().first { span in span.location == textInSight.location + lengthAdded })
        return span.top - textInSight.top
    }

    /// Text typed on the other side of a split, in a section far above: the blocks are counted from the note's start, and the
    /// text read moved down by all that was added (HUNT-1842).
    func testTextAddedInASectionAboveLeavesTheTextInSightWhereItIs() async throws {
        let note = (0..<60).map { number in "## Section \(number)\n\nNotes for section \(number), a line of text.\n\n" }.joined()
        for start in ["## Section", "Notes for section"] {
            let movement = try await movementOfTheTextInSight(of: note, startingWith: start, adding: ["One more line.\n\n", "## One more section\n\n", "Its text.\n\n"],
                                                              after: "## Section 2\n\n")
            XCTAssertEqual(movement, 0, accuracy: 2, start)
        }
    }

    /// The jump is asked for by a value (`headingScrollRequest`), and a link clicked again after scrolling away asks for the same heading.
    func testALinkToAHeadingOfTheNoteScrollsThereEachTimeItIsClicked() async throws {
        let note = "[[#Last part]]\n\n" + Self.paragraphs + "## Last part\n\nThe end.\n\n" + Self.paragraphs
        let headingLocation = (note as NSString).range(of: "## Last part").location
        let (window, _, position) = try await showReadingPane(of: note)
        let linkPlace = try await clickLink(at: 0, in: window, position)
        try await waitUntilAtTheTop(headingLocation, in: window, position)
        // By the keyboard, as the jump gives way to no scroll the test makes in the view itself (HUNT-1848).
        try await press(#selector(NSResponder.scrollToBeginningOfDocument(_:)), in: window)
        XCTAssertLessThan(position.shownVerticalOffset, 1, "The note is back at its top.")
        try click(linkPlace, in: window)
        try await waitUntilAtTheTop(headingLocation, in: window, position)
    }

    /// Has the clicked text answer a key, and gives a jump still under way the time to pull the view back.
    private func press(_ command: Selector, in window: NSWindow) async throws {
        try XCTUnwrap(window.firstResponder).doCommand(by: command)
        try await layOut(window, for: .milliseconds(800))
    }

    private func layOut(_ window: NSWindow, for duration: Duration) async throws {
        let start = ContinuousClock.now
        try await waitUntil("the time is over") {
            window.contentView?.layoutSubtreeIfNeeded()
            return start.duration(to: .now) >= duration
        }
    }

    /// SwiftUI scrolls to where it was asked to once more after the next scroll made in code, as the keys' is: Home after a link
    /// to a heading did nothing, whether the jump still ran or was over (HUNT-1848).
    func testTheKeysThatScrollWorkAtAnyTimeAfterALinkToAHeading() async throws {
        let note = "[[#Last part]]\n\n" + Self.paragraphs + "## Last part\n\nThe end.\n\n" + Self.paragraphs
        let headingLocation = (note as NSString).range(of: "## Last part").location
        for (moment, delay) in [("as the heading comes to the top", 0), ("while the jump makes sure of it", 200), ("long after", 1_500)] {
            for command in [#selector(NSResponder.scrollToBeginningOfDocument(_:)), #selector(NSResponder.moveUp(_:)), #selector(NSResponder.scrollToEndOfDocument(_:))] {
                let (window, _, position) = try await showReadingPane(of: note)
                try await clickLink(at: 0, in: window, position)
                try await waitUntilAtTheTop(headingLocation, in: window, position)
                try await layOut(window, for: .milliseconds(delay))
                let offset = position.shownVerticalOffset
                try await press(command, in: window)
                let name = "\(NSStringFromSelector(command)) \(moment)"
                switch command {
                case #selector(NSResponder.scrollToBeginningOfDocument(_:)): XCTAssertLessThan(position.shownVerticalOffset, 1, name)
                case #selector(NSResponder.moveUp(_:)): XCTAssertEqual(position.shownVerticalOffset, offset - 40, accuracy: 25, name)
                default:
                    let scrollView = try readingScrollView(in: window)
                    XCTAssertEqual(position.shownVerticalOffset, (scrollView.documentView?.frame.height ?? 0) - scrollView.contentView.bounds.height, accuracy: 1, name)
                }
            }
        }
    }

    /// The Outline's jump unfolded the section, a link's in the reading view did nothing.
    func testALinkToAHeadingInAFoldedSectionUnfoldsIt() async throws {
        let note = "[[#Hidden part]]\n\n" + Self.paragraphs + "## Folded part\n\nText.\n\n### Hidden part\n\nThe end.\n\n" + Self.paragraphs
        let source = note as NSString
        let (window, session, position) = try await showReadingPane(of: note)
        XCTAssertTrue(session.toggleFold(atLine: source.range(of: "## Folded part").location))
        try await clickLink(at: 0, in: window, position)
        try await waitUntilAtTheTop(source.range(of: "### Hidden part").location, in: window, position)
        XCTAssertTrue(session.foldedKeys.isEmpty)
    }

    /// While the first jump still brought its heading to the top, a second link's jump was pulled back to it, then went on.
    func testASecondLinkClickedDuringAJumpIsNotPulledBack() async throws {
        let note = "[[#Middle part]]\n\n" + Self.paragraphs + "## Middle part\n\n[[#Last part]]\n\n" + Self.paragraphs + "## Last part\n\nThe end.\n\n" + Self.paragraphs
        let source = note as NSString
        let (window, _, position) = try await showReadingPane(of: note)
        try await clickLink(at: 0, in: window, position)
        // There, but the first jump still makes sure of it for some moments.
        try await waitUntilAtTheTop(source.range(of: "## Middle part").location, in: window, position)
        try await clickLink(at: source.range(of: "[[#Last part]]").location, in: window, position)
        var furthestOffset: CGFloat = 0
        var furthestWayBack: CGFloat = 0
        try await waitUntilTheViewStandsStill(in: window, position) { offset in
            furthestOffset = max(furthestOffset, offset)
            furthestWayBack = max(furthestWayBack, furthestOffset - offset)
        }
        XCTAssertLessThan(furthestWayBack, 100, "The view went back up on its way down.")
        try await waitUntilAtTheTop(source.range(of: "## Last part").location, in: window, position)
    }

    /// The first heading of the name was unfolded for it, and the one asked for stayed hidden.
    func testAJumpToTheSecondHeadingOfANameUnfoldsThatOne() async throws {
        let note = "## Week 1\n\n### Exercises\n\nOne.\n\n## Week 2\n\n### Exercises\n\nTwo.\n"
        let (_, session, _) = try await showReadingPane(of: note)
        XCTAssertTrue(session.toggleFold(atLine: 0))
        let firstWeek = session.foldedKeys
        XCTAssertTrue(session.toggleFold(atLine: (note as NSString).range(of: "## Week 2").location))
        session.unfold(toShow: HeadingScrollRequest(anchor: NotePreviewDocument.anchor(forHeading: "Exercises"), occurrence: 1))
        XCTAssertEqual(session.foldedKeys, firstWeek)
    }

    func testTheAnchorPutsAPointDownARowAtTheTopOfTheView() throws {
        // A row 300 high in a view 1,000 high, a third of the way down the row at the top: the
        // row's top is 100 above the view's. An anchor at y lines up row.minY + 300y with 1,000y.
        let anchor = try XCTUnwrap(MarkdownPreview.anchor(showingAtTop: 1.0 / 3, ofRowWithHeight: 300, inViewWithHeight: 1_000))
        let rowTop = anchor.y * 1_000 - anchor.y * 300
        XCTAssertEqual(rowTop, -100, accuracy: 0.001)
        XCTAssertNil(MarkdownPreview.anchor(showingAtTop: 0.5, ofRowWithHeight: 1_000, inViewWithHeight: 1_000), "No anchor moves a row as tall as the view.")
        XCTAssertNil(MarkdownPreview.anchor(showingAtTop: 0.5, ofRowWithHeight: 300, inViewWithHeight: 0), "Before the view has a height.")
    }
}
#endif
