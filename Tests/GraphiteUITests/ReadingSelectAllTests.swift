/**
 * File: ReadingSelectAllTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Select All in the reading view on the Mac selects every text of the note, those not scrolled to yet too,
 *              and a copy has the text of all of them (`textual.selectsAllTexts(copying:)`, `ReadingWholeNoteCopy`).
 *              Copies go to a pasteboard of the test's own.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
@testable import Textual
import GraphiteTestSupport

@MainActor
final class ReadingSelectAllTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/Vault", isDirectory: true)

    // MARK: The text of a note

    func testTheWholeNotesTextIsCopiedInTheOrderItIsRead() async throws {
        let embeddedPath = try VaultPath("Other.md")
        let blocks: [RenderedBlock] = [
            .properties([], hiddenKeys: []),
            .heading(id: 1, level: 2, text: "Tides", anchor: "Tides"),
            .markdown(id: 2, text: "The **moon** pulls.\n\n- high\n- low"),
            .image(id: 3, path: try VaultPath("sea.png"), location: root.appendingPathComponent("sea.png"), displaySize: nil, version: 0),
            .callout(id: 4, type: "note", title: "Why", folding: .collapsed, body: [.markdown(id: 5, text: "Gravity.")]),
            .callout(id: 6, type: "tip", title: "💡", folding: .notFoldable, body: [.markdown(id: 7, text: "Twice a day.")]),
            .transclusion(id: 8, path: embeddedPath, heading: nil, body: [.markdown(id: 9, text: "From the other note.")]),
            .base(id: 10, yaml: "views: []"),
            .markdown(id: 11, text: "```swift\nlet tides = 2\n```"),
            .footnotes(id: 12, notes: [RenderedFootnote(number: 1, text: "Newton.\n\nPrincipia."), RenderedFootnote(number: 2, text: "Laplace.")]),
        ]
        let copy = ReadingWholeNoteCopy(root: root, drawsCalloutLayouts: false, pluginsDrawCodeBlocks: true)
        XCTAssertEqual(copy.markdownTexts(of: blocks), [
            "## Tides", "The **moon** pulls.\n\n- high\n- low", "Why", "Gravity.", "Twice a day.", "From the other note.",
            "```swift\nlet tides = 2\n```", "1. Newton.\n\n   Principia.\n2. Laplace.",
        ])
        let copied = await copy.copiedText(of: blocks)
        XCTAssertTrue(copied.plainText.hasPrefix("Tides\n\nThe moon pulls.\n\n"), copied.plainText)
        for text in ["high", "low", "Why\n\nGravity.\n\nTwice a day.\n\nFrom the other note.\n\nlet tides = 2\n\n", "Newton.", "Principia.", "Laplace."] {
            XCTAssertTrue(copied.plainText.contains(text), "\(text) is missing in \(copied.plainText)")
        }
        XCTAssertTrue(copied.html.hasPrefix("<h2>Tides</h2>"), copied.html)
        XCTAssertTrue(copied.html.contains("<strong>moon</strong>"), copied.html)
    }

    func testACalloutLaidOutAsItsBlocksHasNoTitleAndAPluginsBlockIsCopiedOnlyWhereItIsShownAsCode() throws {
        let blocks: [RenderedBlock] = [
            .callout(id: 1, type: CalloutLayout.columnsType, title: "Multi column", folding: .notFoldable, body: [.markdown(id: 2, text: "Left")]),
            .pluginCodeBlock(id: 3, language: "tasks", source: "not done", note: try VaultPath("Note.md"), firstLine: nil, lineCount: 1),
        ]
        XCTAssertEqual(ReadingWholeNoteCopy(root: root, drawsCalloutLayouts: true, pluginsDrawCodeBlocks: true).markdownTexts(of: blocks), ["Left"])
        XCTAssertEqual(ReadingWholeNoteCopy(root: root, drawsCalloutLayouts: false, pluginsDrawCodeBlocks: false).markdownTexts(of: blocks),
                       ["Multi column", "Left", "```tasks\nnot done\n```"])
    }

    #if os(macOS)
    // MARK: The selection

    private static let paragraphCount = 200

    /// Paragraphs in a lazy stack, as the reading view lays out a note's blocks, with one that is out of the group.
    private func showParagraphs(copying: @escaping @MainActor () async -> CopiedText) -> NSWindow {
        let paragraphs = ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                StructuredText(markdown: "Left out").textual.excludedFromSelectAll()
                ForEach(0..<Self.paragraphCount, id: \.self) { index in StructuredText(markdown: "Paragraph \(index) of the note.") }
            }
            .textual.selectsAllTexts(copying: copying)
        }
        .textual.textSelection(.enabled)
        .frame(width: 400, height: 300)
        let window = SilentKeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: paragraphs)
        window.showInvisibly()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in window.close() }
        return window
    }

    private func views<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
        guard let view else { return [] }
        return ((view as? View).map { found in [found] } ?? []) + view.subviews.flatMap { subview in views(type, in: subview) }
    }

    /// The text views on screen from the top down, the one left out first.
    private func shownTexts(in window: NSWindow) -> [NSTextInteractionView] {
        views(NSTextInteractionView.self, in: window.contentView).filter { view in view.model.hasText && !view.isHiddenOrHasHiddenAncestor }.sorted { firstView, secondView in
            firstView.convert(firstView.bounds, to: nil).maxY > secondView.convert(secondView.bounds, to: nil).maxY
        }
    }

    private func press(on view: NSTextInteractionView, clickCount: Int, in window: NSWindow) throws {
        let point = view.convert(CGPoint(x: 5, y: 8), to: nil)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clickCount, pressure: 1))
        view.mouseDown(with: event)
    }

    private let copyItem = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "")

    func testSelectAllTakesEveryTextAndACopyStillHasThemWhenTheClickedOneIsScrolledAway() async throws {
        let window = showParagraphs { CopiedText(plainText: "the whole note", html: "<p>the whole note</p>") }
        try await waitUntil("the paragraphs are shown") { window.layoutIfNeeded(); return self.shownTexts(in: window).count > 5 }
        let clicked = shownTexts(in: window)[2]
        try press(on: clicked, clickCount: 1, in: window)
        XCTAssertTrue(window.firstResponder === clicked)
        XCTAssertFalse(clicked.validateUserInterfaceItem(copyItem))

        clicked.selectAll(nil)
        let coordinator = try XCTUnwrap(clicked.model.coordinator)
        XCTAssertTrue(coordinator.selectsAllTexts)
        XCTAssertTrue(shownTexts(in: window)[1].validateUserInterfaceItem(copyItem), "Every text of the note offers Copy.")
        XCTAssertFalse(shownTexts(in: window)[0].validateUserInterfaceItem(copyItem), "The one left out is not selected.")
        let responder = try XCTUnwrap(window.firstResponder as? TextGroupResponderView, "The keyboard is with the note, not with one paragraph.")

        let scrollView = try XCTUnwrap(views(NSScrollView.self, in: window.contentView).first)
        scrollView.contentView.scroll(to: CGPoint(x: 0, y: (scrollView.documentView?.frame.height ?? 0) - 300))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        try await waitUntil("the clicked paragraph is put away") {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            return clicked.window == nil || clicked.isHiddenOrHasHiddenAncestor
        }
        XCTAssertTrue(window.firstResponder === responder)
        XCTAssertTrue(responder.validateUserInterfaceItem(copyItem))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("copied before", forType: .string)
        responder.copyAllTexts(to: pasteboard)
        XCTAssertNil(pasteboard.string(forType: .string), "A paste before the text is there does not take the old one for it.")
        try await waitUntil("the note is copied") { pasteboard.string(forType: .string) != nil }
        XCTAssertEqual(pasteboard.string(forType: .string), "the whole note")
        XCTAssertEqual(pasteboard.string(forType: .html), "<p>the whole note</p>")

        // ⇧ with an arrow has nothing to extend, and makes no alert.
        responder.doCommand(by: #selector(NSResponder.moveRightAndModifySelection(_:)))
        XCTAssertEqual((window as? SilentKeyWindow)?.unansweredCommands, [])

        // A click ends it, and nothing is left to copy.
        try press(on: try XCTUnwrap(shownTexts(in: window).last), clickCount: 1, in: window)
        XCTAssertFalse(coordinator.selectsAllTexts)
        XCTAssertFalse(responder.validateUserInterfaceItem(copyItem))
    }

    /// SwiftUI's scroll view answers no scrolling command, so after a click in a text the arrows only sounded an alert. After
    /// Select All they go on scrolling when a palette, as the quick switcher, was opened and closed.
    func testTheKeysThatScrollDoSoFromATextAndFromTheWholeNote() async throws {
        let window = showParagraphs { CopiedText(plainText: "", html: "") }
        try await waitUntil("the paragraphs are shown") { window.layoutIfNeeded(); return self.shownTexts(in: window).count > 5 }
        let clipView = try XCTUnwrap(views(NSScrollView.self, in: window.contentView).first).contentView
        let clicked = shownTexts(in: window)[1]
        try press(on: clicked, clickCount: 1, in: window)
        clicked.doCommand(by: #selector(NSResponder.moveDown(_:)))
        XCTAssertEqual(clipView.bounds.minY, 40)
        clicked.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(clipView.bounds.minY, 0)
        clicked.doCommand(by: #selector(NSResponder.moveUp(_:)))
        XCTAssertEqual(clipView.bounds.minY, 0, "It stops at the top.")

        // The clicked paragraph is put away once it is scrolled out of sight, and the next key has to scroll on.
        clicked.doCommand(by: #selector(NSResponder.scrollPageDown(_:)))
        try await waitUntil("the note takes the keyboard of the paragraph put away") {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            return window.firstResponder is TextGroupResponderView
        }
        let responder = try XCTUnwrap(window.firstResponder as? TextGroupResponderView)
        XCTAssertFalse(responder.validateUserInterfaceItem(copyItem), "Nothing is selected by that.")
        let firstPage = clipView.bounds.minY
        responder.doCommand(by: #selector(NSResponder.scrollPageDown(_:)))
        XCTAssertGreaterThan(clipView.bounds.minY, firstPage + 200)
        responder.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
        XCTAssertEqual(clipView.bounds.minY, 0)

        responder.selectAll(nil)
        let coordinator = try XCTUnwrap(clicked.model.coordinator)
        XCTAssertTrue(coordinator.selectsAllTexts)
        let palette = PaletteKeyboardReturnView()
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 100, height: 22))
        palette.addSubview(field)
        try XCTUnwrap(window.contentView).addSubview(palette)
        XCTAssertTrue(window.makeFirstResponder(field))
        XCTAssertFalse(coordinator.selectsAllTexts)
        palette.removeFromSuperview()
        try await waitUntil("the note has the keyboard again") { window.firstResponder === responder }
        responder.doCommand(by: #selector(NSResponder.scrollPageDown(_:)))
        let page = clipView.bounds.minY
        XCTAssertGreaterThan(page, 200)
        let space = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        responder.keyDown(with: space)
        XCTAssertEqual(clipView.bounds.minY, 0, "Space with Shift goes a page back.")
        XCTAssertEqual((window as? SilentKeyWindow)?.unansweredCommands, [])
    }

    func testSomethingElseCopiedMeanwhileStays() async throws {
        let copyingBegan = expectation(description: "The note's text is asked for.")
        let (texts, continuation) = AsyncStream.makeStream(of: CopiedText.self)
        let window = showParagraphs {
            copyingBegan.fulfill()
            var iterator = texts.makeAsyncIterator()
            return await iterator.next() ?? CopiedText(plainText: "", html: "")
        }
        try await waitUntil("the paragraphs are shown") { window.layoutIfNeeded(); return self.shownTexts(in: window).count > 5 }
        shownTexts(in: window)[1].selectAll(nil)
        let responder = try XCTUnwrap(window.firstResponder as? TextGroupResponderView)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        responder.copyAllTexts(to: pasteboard)
        await fulfillment(of: [copyingBegan], timeout: 20)
        pasteboard.clearContents()
        pasteboard.setString("copied later", forType: .string)
        continuation.yield(CopiedText(plainText: "the whole note", html: ""))
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(pasteboard.string(forType: .string), "copied later")
    }

    /// A right click does not move the keyboard. The menu's Copy went to the paragraph that has it, whose selection had
    /// just ended.
    func testTheMenuOfAParagraphCopiesItsOwnSelectionWhereverTheKeyboardIs() async throws {
        let window = showParagraphs { CopiedText(plainText: "", html: "") }
        try await waitUntil("the paragraphs are shown") { window.layoutIfNeeded(); return self.shownTexts(in: window).count > 5 }
        let texts = shownTexts(in: window)
        try press(on: texts[1], clickCount: 2, in: window)
        XCTAssertTrue(window.firstResponder === texts[1])
        let rightClick = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: texts[2].convert(CGPoint(x: 5, y: 8), to: nil), modifierFlags: [],
                                                          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                          pressure: 1))
        let menu = try XCTUnwrap(texts[2].menu(for: rightClick))
        menu.update()
        let copyItem = try XCTUnwrap(menu.items.first { item in item.action == #selector(NSText.copy(_:)) })
        XCTAssertTrue(copyItem.target === texts[2])
        XCTAssertTrue(copyItem.isEnabled)
        XCTAssertNil(texts[1].model.selectedRange)
        XCTAssertNotNil(texts[2].model.selectedRange)
    }

    /// Only the last selection was copied, but the one made before in another paragraph went on being drawn.
    func testSelectingInOneParagraphEndsTheSelectionInAnother() async throws {
        let window = showParagraphs { CopiedText(plainText: "", html: "") }
        try await waitUntil("the paragraphs are shown") { window.layoutIfNeeded(); return self.shownTexts(in: window).count > 5 }
        let texts = shownTexts(in: window)
        try press(on: texts[1], clickCount: 2, in: window)
        XCTAssertNotNil(texts[1].model.selectedRange)
        try press(on: texts[2], clickCount: 2, in: window)
        XCTAssertNotNil(texts[2].model.selectedRange)
        XCTAssertNil(texts[1].model.selectedRange)
        // The keyboard given to anything else, as the text left out: a copy is of that, so nothing else looks selected.
        texts[2].selectAll(nil)
        let coordinator = try XCTUnwrap(texts[2].model.coordinator)
        XCTAssertTrue(coordinator.selectsAllTexts)
        texts[2].selectAll(nil)
        XCTAssertTrue(coordinator.selectsAllTexts, "Select All a second time changes nothing.")
        try press(on: texts[0], clickCount: 2, in: window)
        XCTAssertFalse(coordinator.selectsAllTexts)
        // A word selected after Select All is the selection alone.
        texts[2].selectAll(nil)
        XCTAssertNil(texts[2].model.selectedRange)
        try press(on: texts[3], clickCount: 2, in: window)
        XCTAssertEqual(texts[3].model.coordinator?.selectsAllTexts, false)
        XCTAssertNotNil(texts[3].model.selectedRange)
    }
    #endif
}
