/**
 * File: UiEditorMacRenderedBlocksTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The Mac's Live Preview draws tables, math, callouts, diagrams and the other rendered blocks as views over
 *              their concealed source, as the iPad does.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.20
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport
import MermaidDiagrams

/// The Mac's Live Preview draws tables, math, callouts and the other rendered blocks as views
/// over their concealed source, as the iPad does: a block shows its source while the cursor is
/// in it, a click on its view puts the cursor there, and only the blocks TextKit has laid out
/// have views.
@MainActor
final class UiEditorMacRenderedBlocksTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows = []
        try await super.tearDown()
    }

    private static let tableNote = "Intro line\n\n| Year | Rate |\n| --- | --- |\n| 2024 | 2.0 |\n| 2025 | 1.8 |\n\nAfter the table\n"
    private static var tableRange: NSRange {
        let source = tableNote as NSString
        let start = source.range(of: "| Year").location
        return NSRange(location: start, length: source.range(of: "\nAfter").location - start)
    }

    /// - Parameter prepare: What a test does with the text view once it is connected, before it is laid out for the first time.
    private func makeEditor(text: String, width: CGFloat = 700, height: CGFloat = 500,
                            prepare: (MarkdownMacTextView) throws -> Void = { _ in }) async throws -> (NativeMarkdownEditor.Coordinator, MarkdownMacTextView, NSScrollView) {
        let vault = try TemporaryVault.make(prefix: "Vault", for: self).root
        try Data(text.utf8).write(to: vault.appendingPathComponent("Note.md"))
        let store = VaultStore(root: vault)
        let notePath = try VaultPath("Note.md")
        let session = try MarkdownSession(path: notePath, snapshot: try await store.read(notePath), store: store, didSave: { _ in })
        var configuration = EditorConfiguration()
        configuration.mode = .livePreview
        let coordinator = NativeMarkdownEditor.Coordinator(session: session, configuration: configuration)
        coordinator.environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 0,
                                                         resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        let scrollView = MarkdownMacTextView.makeScrollableTextView()
        let textView = try XCTUnwrap(scrollView.documentView as? MarkdownMacTextView)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.textContainerInset = CGSize(width: 32, height: 32)
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.delegate = coordinator
        coordinator.connect(textView)
        try prepare(textView)
        coordinator.restyleEverything(in: textView)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = scrollView
        // The note has keyboard focus, as after a click in it: markup shows at the cursor only then.
        window.makeFirstResponder(textView)
        scrollView.frame = NSRect(x: 0, y: 0, width: width, height: height)
        textView.frame.size.width = width
        scrollView.layoutSubtreeIfNeeded()
        return (coordinator, textView, scrollView)
    }

    private func blockViews(in textView: NSTextView) -> [NSView] {
        textView.subviews.filter { subview in subview is NSHostingView<AnyView> }.sorted { leftView, rightView in leftView.frame.minY < rightView.frame.minY }
    }

    private func isConcealed(_ location: Int, in textView: NSTextView) -> Bool {
        ((textView.textStorage?.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.maximumLineHeight ?? 0) == 0.01
    }

    private func moveCursor(to selection: NSRange, in textView: NSTextView, _ coordinator: NativeMarkdownEditor.Coordinator) {
        textView.setSelectedRange(selection)
        coordinator.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: textView))
    }

    private func type(_ typedText: String, in textView: NSTextView, _ coordinator: NativeMarkdownEditor.Coordinator) {
        textView.insertText(typedText, replacementRange: textView.selectedRange())
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
    }

    /// A lecture's citation line, quoted and starting with bold text: in the Mac's editor its
    /// wrapped line started at the margin, under the quote's bar. Checked with the cursor
    /// elsewhere, after it passes through the line, and after typing in the line.
    /// `waitUntil`, with the windows laid out and drawn before each check, as AppKit does
    /// between run-loop turns, so that the block views the editor adds have their frames.
    private func awaitConditionAfterLayout(timeoutSeconds: TimeInterval = 5, _ condition: () -> Bool) async throws {
        try await waitUntil(timeoutSeconds: timeoutSeconds) {
            windows.forEach { window in window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded() }
            return condition()
        }
    }

    func testAWrappedQuoteStartingWithBoldTextStartsItsSecondLineUnderItsText() async throws {
        let text = "Intro\n\n> **Lecture 4, Memory-Centric Computing II** - Dr. Geraldo F. Oliveira · SAFARI Research Group, ETH Zürich, and Huawei Zürich · 2 October 2026\n\nAfter the quote.\n"
        // The coordinator is the text view's delegate, which the text view holds weakly.
        let (coordinator, textView, _) = try await makeEditor(text: text)
        defer { withExtendedLifetime(coordinator) {} }
        let quoteStart = (text as NSString).range(of: "> **").location
        func lineStarts() throws -> (first: CGFloat, second: CGFloat) {
            let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
            textLayoutManager.ensureLayout(for: textLayoutManager.documentRange)
            let contentStorage = try XCTUnwrap(textLayoutManager.textContentManager as? NSTextContentStorage)
            let location = try XCTUnwrap(contentStorage.location(contentStorage.documentRange.location, offsetBy: quoteStart + 4))
            let fragment = try XCTUnwrap(textLayoutManager.textLayoutFragment(for: location))
            XCTAssertGreaterThan(fragment.textLineFragments.count, 1, "The quote wraps")
            let firstLine = fragment.textLineFragments[0]
            let secondLine = fragment.textLineFragments[1]
            let textOffsetInFirstLine = 4 - (contentStorage.offset(from: contentStorage.documentRange.location, to: fragment.rangeInElement.location) - quoteStart)
            return (firstLine.locationForCharacter(at: textOffsetInFirstLine).x + firstLine.typographicBounds.minX,
                    secondLine.locationForCharacter(at: secondLine.characterRange.location).x + secondLine.typographicBounds.minX)
        }
        var starts = try lineStarts()
        XCTAssertGreaterThan(starts.second, 6, "The second line clears the bar")
        XCTAssertEqual(starts.second, starts.first, accuracy: 2, "The second line starts under the first line's text")

        textView.setSelectedRange(NSRange(location: quoteStart + 20, length: 0))
        try await Task.sleep(for: .milliseconds(50))
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        try await Task.sleep(for: .milliseconds(50))
        starts = try lineStarts()
        XCTAssertGreaterThan(starts.second, 6, "After the cursor passed through, the second line still clears the bar")

        textView.setSelectedRange(NSRange(location: quoteStart + 20, length: 0))
        textView.insertText("x", replacementRange: textView.selectedRange())
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        try await Task.sleep(for: .milliseconds(50))
        starts = try lineStarts()
        XCTAssertGreaterThan(starts.second, 6, "After typing in it, the second line still clears the bar")
    }

    /// TextKit leaves the last line's spacing out of the text's height, and the block stands in it.
    func testANoteThatEndsWithALongTableScrollsToItsLastRow() async throws {
        let rows = (1...40).map { number in "| \(number) | Row |" }.joined(separator: "\n")
        let (coordinator, textView, scrollView) = try await makeEditor(text: "Intro\n\n| Number | Name |\n| --- | --- |\n" + rows)
        defer { withExtendedLifetime(coordinator) {} }
        let room = EditorRoomBelowText.height(forVisibleHeight: scrollView.contentView.bounds.height)
        try await awaitConditionAfterLayout {
            guard let table = self.blockViews(in: textView).last, table.frame.height > scrollView.contentView.bounds.height else { return false }
            return textView.frame.height >= table.frame.maxY + room
        }
    }

    /// A block's view offers "Edit Source" on a secondary click from an AppKit menu of its
    /// own, which SwiftUI does not work out again each time the view is drawn.
    func testABlockViewOffersEditSourceOnASecondaryClick() throws {
        var revealed = false
        let host = RenderedBlockHost.makeRenderedBlockHost(root: RenderedBlockRoot(view: AnyView(Text("Block")), revealSource: { revealed = true }))
        host.frame = CGRect(x: 0, y: 0, width: 200, height: 40)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        windows.append(window)
        window.contentView = host
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: 20, y: 20), modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let item = try XCTUnwrap(host.menu(for: click)?.items.first { item in item.title == "Edit Source" })
        _ = item.target?.perform(item.action)
        XCTAssertTrue(revealed)
    }

    func testATableAwayFromTheCursorIsDrawnOverItsConcealedSource() async throws {
        let (_, textView, _) = try await makeEditor(text: Self.tableNote)
        let tableRange = Self.tableRange
        XCTAssertTrue(isConcealed(tableRange.location + 3, in: textView), "The table's source is concealed")
        XCTAssertFalse(isConcealed((Self.tableNote as NSString).range(of: "After").location, in: textView), "The text after it shows")
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let tableView = try XCTUnwrap(blockViews(in: textView).first)
        let textContainer = try XCTUnwrap(textView.textContainer)
        // A table's view reaches a grip's size into the side margin, its content at the column (RenderedBlockTableRoom).
        XCTAssertEqual(tableView.frame.minX, textView.textContainerOrigin.x + textContainer.lineFragmentPadding - TableGripsGeometry.thickness)
        XCTAssertGreaterThan(tableView.frame.minY, textView.textContainerOrigin.y + 10, "Below the intro line")
        // Once measured, the table's last line reserves its view's height, so the text after it starts below.
        try await awaitConditionAfterLayout {
            let lastLineStyle = textView.textStorage?.attribute(.paragraphStyle, at: NSMaxRange(tableRange) - 1, effectiveRange: nil) as? NSParagraphStyle
            return lastLineStyle?.paragraphSpacing == tableView.frame.height
        }
        XCTAssertGreaterThan(tableView.frame.height, 60, "Three rows are taller than a line")
    }

    func testTheCursorInABlockShowsItsSourceAndLeavingDrawsItAgain() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.tableNote)
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let tableView = try XCTUnwrap(blockViews(in: textView).first)
        moveCursor(to: NSRange(location: Self.tableRange.location + 4, length: 0), in: textView, coordinator)
        XCTAssertFalse(isConcealed(Self.tableRange.location + 3, in: textView), "The source shows while the cursor is in it")
        XCTAssertTrue(blockViews(in: textView).isEmpty, "The view leaves at once")
        moveCursor(to: NSRange(location: 2, length: 0), in: textView, coordinator)
        XCTAssertTrue(isConcealed(Self.tableRange.location + 3, in: textView))
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        XCTAssertTrue(blockViews(in: textView).first === tableView, "The view kept off screen comes back, not a new one")
    }

    /// A restyle gives a block's lines new fragments, which TextKit has not laid out when the
    /// views are placed. The Mac waited for TextKit's next layout of the viewport, which could
    /// come only with the next scroll: the reported pictures stayed blank over their space until
    /// then (HUNT-364). No layout or drawing of the window runs between the placement and
    /// the check here, so the view is back only if the editor lays out the viewport itself.
    func testABlockWhoseLinesAreNotLaidOutGetsItsViewWithoutWaitingForAScroll() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.tableNote)
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let textLayoutManager = try XCTUnwrap(textView.textLayoutManager)
        let contentManager = try XCTUnwrap(textLayoutManager.textContentManager)
        coordinator.removeAllBlockViews()
        let start = try XCTUnwrap(contentManager.location(contentManager.documentRange.location, offsetBy: Self.tableRange.location))
        let end = try XCTUnwrap(contentManager.location(start, offsetBy: Self.tableRange.length))
        textLayoutManager.invalidateLayout(for: try XCTUnwrap(NSTextRange(location: start, end: end)))
        XCTAssertNotEqual(textLayoutManager.textLayoutFragment(for: start)?.state, .layoutAvailable, "The table's lines wait for layout")
        coordinator.placeBlockViews(in: textView)
        XCTAssertEqual(blockViews(in: textView).count, 1, "The table's view is placed by this pass, not by a later layout")
    }

    /// A note opened from the file list keeps its cursor at the start without keyboard focus:
    /// a block there is drawn, and shows its source only once the note has focus.
    func testABlockAtTheCursorShowsItsSourceOnlyWhileTheNoteHasKeyboardFocus() async throws {
        let calloutNote = "> [!info] What to check\n> A line inside the callout.\n\nAfter the callout\n"
        let (coordinator, textView, _) = try await makeEditor(text: calloutNote)
        let window = try XCTUnwrap(textView.window)
        moveCursor(to: NSRange(location: 3, length: 0), in: textView, coordinator)
        XCTAssertFalse(isConcealed(3, in: textView), "With focus, the callout under the cursor shows its source")
        window.makeFirstResponder(nil)
        XCTAssertTrue(isConcealed(3, in: textView), "Focus elsewhere, as in the file list, draws the callout")
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        window.makeFirstResponder(textView)
        XCTAssertFalse(isConcealed(3, in: textView), "Focus back in the note shows the source at the cursor again")
        XCTAssertTrue(blockViews(in: textView).isEmpty)
    }

    /// A click on a block's view puts the cursor at the block's start, showing its source.
    func testRevealingABlocksSourcePutsTheCursorInIt() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.tableNote)
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let entryKey = try XCTUnwrap(LivePreviewBlockKey.keys(for: LivePreviewBlockScanner.blocks(in: Self.tableNote as NSString)).first)
        coordinator.revealSource(ofBlockWithKey: entryKey, in: textView)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: Self.tableRange.location, length: 0))
        XCTAssertFalse(isConcealed(Self.tableRange.location + 3, in: textView))
        XCTAssertTrue(blockViews(in: textView).isEmpty)
    }

    /// TextKit lays out the viewport; blocks far below it have no view until they scroll in.
    func testOnlyTheBlocksTextKitHasLaidOutHaveViews() async throws {
        let paragraph = (0..<12).map { lineIndex in "Paragraph line \(lineIndex)." }.joined(separator: "\n")
        let text = (0..<40).map { blockIndex in "\(paragraph)\n\n$$x_{\(blockIndex)} = \(blockIndex)$$\n" }.joined(separator: "\n")
        let (_, textView, scrollView) = try await makeEditor(text: text, height: 500)
        try await awaitConditionAfterLayout { !self.blockViews(in: textView).isEmpty }
        let viewsAtTop = blockViews(in: textView).count
        XCTAssertLessThan(viewsAtTop, 10, "Of 40 blocks, only those near the top have views")
        let lastBlockLocation = (text as NSString).range(of: "$$x_{39}").location
        textView.scrollRangeToVisible(NSRange(location: lastBlockLocation, length: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        try await awaitConditionAfterLayout {
            self.blockViews(in: textView).contains { view in view.frame.intersects(textView.visibleRect) && view.frame.minY > textView.bounds.height / 2 }
        }
        XCTAssertLessThan(blockViews(in: textView).count, 10, "The blocks scrolled away gave up their place on screen")
    }

    /// Left still, the note makes the views of the blocks just below the screen and keeps them, so
    /// the scroll that shows them takes them from the kept views instead of building each within
    /// a frame; no view made ahead stays beside the column, and blocks far below get none.
    func testTheBlocksJustBelowTheScreenHaveViewsReadyOnceTheNoteIsStill() async throws {
        let paragraph = (0..<6).map { lineIndex in "Paragraph line \(lineIndex)." }.joined(separator: "\n")
        let text = (0..<40).map { blockIndex in "\(paragraph)\n\n$$x_{\(blockIndex)} = \(blockIndex)$$\n" }.joined(separator: "\n")
        let (coordinator, textView, scrollView) = try await makeEditor(text: text, height: 500)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { !self.blockViews(in: textView).isEmpty }
        let renderedBlocks = coordinator.styling.renderedBlocks
        let entries = coordinator.styling.textState.blockEntries
        var keptEntries: [LivePreviewBlockEntry] = []
        try await awaitConditionAfterLayout {
            keptEntries = entries.filter { entry in renderedBlocks.hasKeptView(forBlockWithKey: entry.key) }
            return keptEntries.count >= 2 && !renderedBlocks.hasViewsMadeAhead
        }
        let lastEntry = try XCTUnwrap(entries.last)
        XCTAssertFalse(renderedBlocks.hasKeptView(forBlockWithKey: lastEntry.key), "A block far below gets no view ahead of time")
        XCTAssertTrue(blockViews(in: textView).allSatisfy { view in view.frame.minX >= 0 }, "No view made ahead stays beside the column")

        // A screen down: a block whose view was made ahead shows with that view, taken from the kept ones.
        let firstKept = try XCTUnwrap(keptEntries.first)
        textView.scrollRangeToVisible(NSRange(location: firstKept.range.location, length: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        // The window is never shown, so the viewport is laid out here as a shown window's display lays it out.
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        try await awaitConditionAfterLayout { !renderedBlocks.hasKeptView(forBlockWithKey: firstKept.key) }
        XCTAssertTrue(blockViews(in: textView).contains { view in view.frame.intersects(textView.visibleRect) && view.frame.minX >= 0 })
    }

    /// Six PDF embeds just below the screen, as `Embeds/PDFs in every form.md` has them, with the
    /// iPhone's 32 MB for the kept views: the views made ahead stop at what the kept views hold, and
    /// each stays kept. Before, the third pushed out the first, which was made again, without end.
    func testViewsMadeAheadStopAtWhatTheKeptViewsHold() throws {
        let intro = String(repeating: "Intro line.\n", count: 20)
        let text = intro + (1...6).map { index in "![[Slides \(index).pdf]]\n" }.joined(separator: "\n")
        let source = text as NSString
        let blocks = LivePreviewBlockScanner.blocks(in: source)
        let entries = zip(blocks, LivePreviewBlockKey.keys(for: blocks)).map { block, key in LivePreviewBlockEntry(block: block, range: block.range, key: key) }
        XCTAssertEqual(entries.count, 6)
        let renderedBlocks = LivePreviewRenderedBlocks(detachedViewsBudgetMegabytes: 32)
        let textView = NSView(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        let column = RenderedBlockColumn(minX: 0, textContainerTop: 0, width: 600)
        let viewport = NSRange(location: 0, length: (intro as NSString).length)
        renderedBlocks.startMakingViewsAhead()
        var viewsMade = 0
        while viewsMade < 20, renderedBlocks.makeNextViewAhead(below: viewport, in: entries, textView: textView, column: column,
                                                               configuration: EditorConfiguration(),
                                                               makeRootView: { _ in RenderedBlockRoot(view: AnyView(Color.clear), revealSource: {}) }) {
            viewsMade += 1
            renderedBlocks.keepViewsMadeAhead()
        }
        XCTAssertEqual(viewsMade, 2, "Two embeds of 12 MB fit in 32 MB; a third would push out the first")
        XCTAssertEqual(entries.filter { entry in renderedBlocks.hasKeptView(forBlockWithKey: entry.key) }.count, 2)
        XCTAssertFalse(renderedBlocks.hasViewsMadeAhead)
    }

    /// Typing in a paragraph moves the blocks after it; their views stay, not built again.
    func testTypingElsewhereKeepsTheBlocksViews() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.tableNote)
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let tableView = try XCTUnwrap(blockViews(in: textView).first)
        let afterLocation = (Self.tableNote as NSString).range(of: "After").location
        moveCursor(to: NSRange(location: afterLocation, length: 0), in: textView, coordinator)
        type("More ", in: textView, coordinator)
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        XCTAssertTrue(blockViews(in: textView).first === tableView)
        // A line typed above the table moves its view down.
        let tableTop = tableView.frame.minY
        moveCursor(to: NSRange(location: 0, length: 0), in: textView, coordinator)
        type("New first line\n", in: textView, coordinator)
        try await awaitConditionAfterLayout { (self.blockViews(in: textView).first?.frame.minY ?? 0) > tableTop + 5 }
        XCTAssertTrue(blockViews(in: textView).first === tableView)
    }

    /// Typing at the end of a heading restyles the line above it and the picture that line
    /// touches, and TextKit takes a restyled line's height for an estimate until it lays it
    /// out again, which leaves out a hidden line's reserved space. AppKit scrolls the cursor
    /// into view inside the keystroke, so the note jumped up to where the estimates put the
    /// heading, and settled somewhere else: the reported note under two screenshots jumped at
    /// each space typed.
    func testTypingAtTheEndOfAHeadingUnderAPictureLeavesTheNoteWhereItIs() async throws {
        let text = "## Gate\n\n![[first.png|399]]\n\n![[second.png]]\n\n## Flip-flop\n\n![[third.png]]\n![[fourth.png]]"
        let (coordinator, textView, scrollView) = try await makeEditor(text: text, width: 700, height: 500)
        let vault = try XCTUnwrap(coordinator.environment?.root)
        for name in ["first.png", "second.png", "third.png", "fourth.png"] { try writePicture(named: name, in: vault) }
        coordinator.environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 1,
                                                         resolve: { target, _ in try? VaultPath(target) }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        coordinator.refreshBlockViews(in: textView)
        let headingEnd = (text as NSString).range(of: "Flip-flop").upperBound
        moveCursor(to: NSRange(location: headingEnd, length: 0), in: textView, coordinator)
        textView.scrollRangeToVisible(NSRange(location: headingEnd, length: 0))
        // The pictures on screen take their measured heights, and the heading is far enough
        // down the note for a jump to show.
        try await awaitConditionAfterLayout {
            textView.scrollRangeToVisible(NSRange(location: headingEnd, length: 0))
            let pictureViews = self.blockViews(in: textView)
            return scrollView.contentView.bounds.minY > 600 && !pictureViews.isEmpty && pictureViews.allSatisfy { view in view.frame.height > 200 }
        }
        let clipView = scrollView.contentView
        let scrolledOffset = clipView.bounds.minY
        for typedText in [" ", "x", " "] {
            textView.insertText(typedText, replacementRange: textView.selectedRange())
            XCTAssertEqual(clipView.bounds.minY, scrolledOffset, accuracy: 1, "Typing \"\(typedText)\" left the note where it was")
        }
    }

    /// The pictures a note ends with change the room below its text. The view never takes the new height from TextKit's own layout of
    /// the viewport, which it would start again from within itself, but on the next turn.
    func testPicturesAtTheEndNeverResizeTheViewWhileTextKitLaysOutItsText() async throws {
        let text = "## Gate\n\n![[first.png|399]]\n\n![[second.png]]\n\n## Flip-flop\n\n![[third.png]]\n![[fourth.png]]"
        var layoutCount = 0
        let (coordinator, textView, _) = try await makeEditor(text: text, prepare: { textView in
            let placeBlocks = try XCTUnwrap(textView.didLayOutViewport)
            textView.didLayOutViewport = { [weak textView] in
                let height = textView?.frame.height
                placeBlocks()
                layoutCount += 1
                XCTAssertEqual(textView?.frame.height, height, "The view was resized while TextKit laid out its text.")
            }
        })
        defer { withExtendedLifetime(coordinator) {} }
        XCTAssertGreaterThan(layoutCount, 0)
        // The last picture is not there, which shows only once it was looked for: its room is much lower than a picture's then.
        try await awaitConditionAfterLayout {
            let heightOfLastPicture = textView.textStorage.map(EditorRoomBelowText.heightOfBlock(atEndOf:)) ?? 0
            return heightOfLastPicture > 0 && heightOfLastPicture < 100 && abs(textView.appliedRoomBelowText - textView.roomBelowText) <= 0.5
        }
    }

    /// Clicks beside and between the pictures of a line put the cursor there, and what is typed gets a line of its own there
    /// (Docs/Inline-images-todo.md section 6). What the view does with a click is called: SwiftUI's taps in a block's view do not
    /// answer clicks sent to a test's window, a formula's no more than these.
    func testAClickBesideOrBetweenPicturesPutsTheCursorThere() async throws {
        let line = "![[first.png|150]] ![[second.png|150]]"
        let clicks: [(name: String, point: ([CGRect]) -> CGPoint, expected: String)] = [
            ("beside the last", { frames in CGPoint(x: frames[1].maxX + 60, y: frames[1].midY) }, line + "\n\ntyped"),
            ("between the two", { frames in CGPoint(x: (frames[0].maxX + frames[1].minX) / 2, y: frames[0].midY) },
             "![[first.png|150]]\n\ntyped\n\n![[second.png|150]]")
        ]
        for click in clicks {
            let (coordinator, textView, hostingView, frames) = try await makeEditor(showingTwoPicturesOn: line)
            try XCTUnwrap(hostingView.blockMenu?.context.placeCaretBesidePicture, "The line's view takes clicks beside its pictures")(click.point(frames))
            try await awaitConditionAfterLayout { textView.selectedRange().location > 0 }
            type("typed", in: textView, coordinator)
            XCTAssertEqual(textView.string, "Before.\n\n\(click.expected)\n\nAfter.\n", "A click \(click.name)")
        }
    }

    /// A picture that is not there tells no frame, as one still loading: a click beside one of the others then went to the line's end.
    func testAClickBesideAPictureCountsTheOneThatIsNotThere() async throws {
        let (coordinator, textView, hostingView, frames) = try await makeEditor(
            showingTwoPicturesOn: "![[first.png|150]] ![[gone.png|150]] ![[second.png|150]]")
        try XCTUnwrap(hostingView.blockMenu?.context.placeCaretBesidePicture)(CGPoint(x: frames[1].minX - 1, y: frames[1].midY))
        try await awaitConditionAfterLayout { textView.selectedRange().location > 0 }
        type("typed", in: textView, coordinator)
        XCTAssertEqual(textView.string, "Before.\n\n![[first.png|150]] ![[gone.png|150]]\n\ntyped\n\n![[second.png|150]]\n\nAfter.\n")
    }

    /// Return after a click between two pictures makes the same room as the menu's commands.
    func testReturnBetweenTwoPicturesSplitsTheirLine() async throws {
        let (coordinator, textView, hostingView, frames) = try await makeEditor(showingTwoPicturesOn: "![[first.png|150]] ![[second.png|150]]")
        try XCTUnwrap(hostingView.blockMenu?.context.placeCaretBesidePicture)(CGPoint(x: (frames[0].maxX + frames[1].minX) / 2, y: frames[0].midY))
        try await awaitConditionAfterLayout { textView.selectedRange().location > 0 }
        type("\n", in: textView, coordinator)
        type("typed", in: textView, coordinator)
        XCTAssertEqual(textView.string, "Before.\n\n![[first.png|150]]\n\ntyped\n\n![[second.png|150]]\n\nAfter.\n")
    }

    /// Write Before and Write After stand first in a picture's menu, in a group of their own, and split its line at once
    /// (Docs/Inline-images-todo.md section 4).
    func testWritingBeforeOrAfterAPictureFromItsMenuSplitsTheLine() async throws {
        let line = "![[first.png|150]] ![[second.png|150]]", before = "Before.\n\n", after = "\n\nAfter.\n"
        let split = "\(before)![[first.png|150]]\n\ntyped\n\n![[second.png|150]]\(after)"
        let commands: [(picture: Int, title: String, expected: String)] = [
            (0, "Write After", split), (1, "Write Before", split),
            (0, "Write Before", "\(before)typed\n\n\(line)\(after)"), (1, "Write After", "\(before)\(line)\n\ntyped\(after)")
        ]
        for command in commands {
            let (coordinator, textView, hostingView, frames) = try await makeEditor(showingTwoPicturesOn: line)
            let point = CGPoint(x: frames[command.picture].midX, y: frames[command.picture].midY)
            let menu = try XCTUnwrap(hostingView.blockMenu).makeMenu(at: point, isFlipped: true, height: hostingView.bounds.height)
            XCTAssertEqual(menu.items.prefix(3).map { item in item.isSeparatorItem ? "-" : item.title }, ["Write Before", "Write After", "-"])
            let item = try XCTUnwrap(menu.items.first { item in item.title == command.title })
            XCTAssertTrue(NSApplication.shared.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
            try await awaitConditionAfterLayout { textView.selectedRange().location > 0 }
            type("typed", in: textView, coordinator)
            XCTAssertEqual(textView.string, command.expected, "\(command.title), picture \(command.picture)")
        }
    }

    func testThePictureOfAListItemOffersNoWritingBesideIt() async throws {
        let (_, _, hostingView, frames) = try await makeEditor(showingTwoPicturesOn: "- ![[first.png|150]] ![[second.png|150]]")
        let titles = try XCTUnwrap(hostingView.blockMenu).makeMenu(at: CGPoint(x: frames[0].midX, y: frames[0].midY)).items.map(\.title)
        XCTAssertFalse(titles.contains("Write After"))
        XCTAssertTrue(titles.contains("Edit Source"))
    }

    /// A note with `line` between two paragraphs, once first.png and second.png are drawn, and where they are in the line's view.
    private func makeEditor(showingTwoPicturesOn line: String) async throws
        -> (NativeMarkdownEditor.Coordinator, NSTextView, RenderedBlockHostingView, [CGRect]) {
        let (coordinator, textView, _) = try await makeEditor(text: "Before.\n\n\(line)\n\nAfter.\n")
        let vault = try XCTUnwrap(coordinator.environment?.root)
        for name in ["first.png", "second.png"] { try writePicture(named: name, in: vault) }
        coordinator.environment = LivePreviewEnvironment(root: vault, textSize: 17, colorsEnabled: true, paletteHexByName: [:], drawingVersion: 1,
                                                         resolve: { target, _ in try? VaultPath(target) }, open: { _ in },
                                                         follow: { _, _ in }, updateProperties: nil)
        coordinator.refreshBlockViews(in: textView)
        var frames: [CGRect] = []
        try await awaitConditionAfterLayout {
            let menu = (self.blockViews(in: textView).first as? RenderedBlockHostingView)?.blockMenu
            frames = menu?.context.drawnPictures?.frames.map(\.frame) ?? []
            return frames.count == 2 && frames.allSatisfy { frame in frame.width > 100 }
        }
        return (coordinator, textView, try XCTUnwrap(blockViews(in: textView).first as? RenderedBlockHostingView), frames)
    }

    private func writePicture(named name: String, in vault: URL) throws {
        let width = 800, height = 600
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let picture = try XCTUnwrap(context.makeImage())
        try XCTUnwrap(NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])).write(to: vault.appendingPathComponent(name))
    }

    private static let diagramCode = "flowchart TD\n  A[Start] --> B{Done?}\n  B -->|yes| C[End]"
    private static let diagramNote = "Intro line\n\n```mermaid\n\(diagramCode)\n```\n\nAfter the diagram\n"
    /// The fence, closing line and line break included.
    private static var diagramRange: NSRange {
        let source = diagramNote as NSString
        let start = source.range(of: "```mermaid").location
        return NSRange(location: start, length: NSMaxRange(source.range(of: "```\n\nAfter")) - "\nAfter".utf16.count - start)
    }

    /// The height a block's view reports for a flowchart: the diagram as the reading view lays it out in the note's text
    /// font (the system's) and size (17 points), with the space `LivePreviewWidgetView` keeps above and below every block.
    private func reportedHeight(ofFlowchart code: String) -> CGFloat {
        let request = LivePreviewDiagramRequest(source: code, font: DiagramFont(postScriptName: nil, size: 17))
        guard case .diagram(.drawn(let flowchart, _)) = LivePreviewDiagramPreparation.content(of: request) else {
            XCTFail("The flowchart is drawn natively")
            return 0
        }
        let blockVerticalPadding: CGFloat = 8
        return flowchart.scene.size.height + blockVerticalPadding
    }

    /// The view over the fence holds the diagram itself: its height is the laid-out diagram's, not the code's.
    func testADiagramAwayFromTheCursorIsDrawnOverItsConcealedFence() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.diagramNote)
        // The coordinator is the text view's delegate, which the text view holds weakly; it reserves the heights views report.
        defer { withExtendedLifetime(coordinator) {} }
        let source = Self.diagramNote as NSString
        let diagramRange = Self.diagramRange
        XCTAssertEqual(source.substring(with: diagramRange), "```mermaid\n\(Self.diagramCode)\n```\n")
        XCTAssertTrue(isConcealed(source.range(of: "flowchart").location, in: textView), "The fence is concealed")
        XCTAssertFalse(isConcealed(source.range(of: "After").location, in: textView), "The text after it shows")
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let diagramView = try XCTUnwrap(blockViews(in: textView).first)
        let expectedHeight = reportedHeight(ofFlowchart: Self.diagramCode)
        try await awaitConditionAfterLayout {
            let lastLineStyle = textView.textStorage?.attribute(.paragraphStyle, at: NSMaxRange(diagramRange) - 1, effectiveRange: nil) as? NSParagraphStyle
            return abs((lastLineStyle?.paragraphSpacing ?? 0) - expectedHeight) < 1 && abs(diagramView.frame.height - expectedHeight) < 1
        }
        XCTAssertGreaterThan(diagramView.frame.minY, textView.textContainerOrigin.y + 10, "Below the intro line")
    }

    func testTheCursorInADiagramShowsItsSourceAndLeavingDrawsItAgain() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.diagramNote)
        let codeLocation = (Self.diagramNote as NSString).range(of: "A[Start]").location
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let diagramView = try XCTUnwrap(blockViews(in: textView).first)
        moveCursor(to: NSRange(location: codeLocation, length: 0), in: textView, coordinator)
        XCTAssertFalse(isConcealed(codeLocation, in: textView), "The source shows while the cursor is in it")
        XCTAssertTrue(blockViews(in: textView).isEmpty, "The view leaves at once")
        moveCursor(to: NSRange(location: 2, length: 0), in: textView, coordinator)
        XCTAssertTrue(isConcealed(codeLocation, in: textView))
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        XCTAssertTrue(blockViews(in: textView).first === diagramView, "The view kept off screen comes back, not a new one")
    }

    /// Code typed in the fence is drawn once the cursor leaves it: the block is found again with its new code.
    func testADiagramEditedInItsSourceIsDrawnAgainWithTheNewCode() async throws {
        let (coordinator, textView, _) = try await makeEditor(text: Self.diagramNote)
        defer { withExtendedLifetime(coordinator) {} }
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 1 }
        let source = Self.diagramNote as NSString
        let lastNodeEnd = NSMaxRange(source.range(of: "C[End]"))
        // As the note's editor sets it up: AppKit's smart dashes would turn the typed `-->` into `—>`.
        textView.isAutomaticDashSubstitutionEnabled = false
        moveCursor(to: NSRange(location: lastNodeEnd, length: 0), in: textView, coordinator)
        type("\n  C --> D[Archive]", in: textView, coordinator)
        XCTAssertTrue(blockViews(in: textView).isEmpty, "The source shows while the cursor is in it")
        moveCursor(to: NSRange(location: 2, length: 0), in: textView, coordinator)
        let expectedHeight = reportedHeight(ofFlowchart: Self.diagramCode + "\n  C --> D[Archive]")
        XCTAssertGreaterThan(expectedHeight, reportedHeight(ofFlowchart: Self.diagramCode) + 20, "A fourth rank makes it taller")
        try await awaitConditionAfterLayout {
            self.blockViews(in: textView).count == 1 && abs((self.blockViews(in: textView).first?.frame.height ?? 0) - expectedHeight) < 1
        }
    }

    func testCalloutsMathAndRulesAreRenderedAndCodeIsNot() async throws {
        let text = "Intro\n\n> [!note] Title\n> Body\n\n$$a^2$$\n\n---\n\n```swift\nlet x = 1\n```\n\nEnd\n"
        let (_, textView, _) = try await makeEditor(text: text)
        try await awaitConditionAfterLayout { self.blockViews(in: textView).count == 3 }
        let source = text as NSString
        XCTAssertTrue(isConcealed(source.range(of: "> [!note]").location + 2, in: textView))
        XCTAssertTrue(isConcealed(source.range(of: "$$a").location + 1, in: textView))
        XCTAssertFalse(isConcealed(source.range(of: "let x").location, in: textView), "Fenced code stays styled text")
    }
}
#endif
