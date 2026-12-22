/**
 * File: ReadingCodeCopyButtonTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The Copy button of the reading view's code blocks: it shows while the pointer is over the block, copies the
 *              code as written without its fences, leaves the block as tall as it was, and is not there where no copying
 *              is given (paper, slides, cards and Live Preview).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import Textual
import XCTest
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class ReadingCodeCopyButtonTests: XCTestCase {
    /// A click in the key window reaches its views at once, without bringing the test process in front.
    private final class AlwaysKeyWindow: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { false }
    }

    @MainActor private final class Shown {
        var copies: [String] = []
        var height: CGFloat = 0
    }

    private static let windowSize = CGSize(width: 400, height: 400)

    private func show(_ markdown: String, in shown: Shown, copying: ReadingCodeCopying?) -> NSWindow {
        NSApplication.shared.setActivationPolicy(.accessory)
        let codeStyle = ObsidianCodeBlockStyle(monospaceFont: .system(size: 14, design: .monospaced))
        let text = StructuredText(markdown, parser: ObsidianMarkdownParser(baseURL: nil, textSize: 16))
            .textual.codeBlockStyle(codeStyle)
            .textual.textSelection(.enabled)
            .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in shown.height = height }
            .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .topLeading)
            .environment(\.readingCodeCopying, copying)
        let window = AlwaysKeyWindow(contentRect: CGRect(origin: .zero, size: Self.windowSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: text)
        window.showInvisibly()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in
            window.close()
            NSApp.discardEvents(matching: .any, before: nil)
        }
        return window
    }

    private func pointerView(in view: NSView?) -> CodeBlockPointerView? {
        guard let view else { return nil }
        if let pointerView = view as? CodeBlockPointerView { return pointerView }
        for subview in view.subviews { if let found = pointerView(in: subview) { return found } }
        return nil
    }

    private func movePointer(over pointerView: CodeBlockPointerView, isInside: Bool) throws {
        let event = try XCTUnwrap(NSEvent.enterExitEvent(with: isInside ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
                                                         windowNumber: pointerView.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                         trackingNumber: 0, userData: nil))
        if isInside { pointerView.mouseEntered(with: event) } else { pointerView.mouseExited(with: event) }
    }

    /// Where the button is drawn in the block's upper right corner.
    private func clickButton(of pointerView: CodeBlockPointerView, in window: NSWindow) throws {
        let block = pointerView.convert(pointerView.bounds, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: block.maxX - 17, y: block.maxY - 14), modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                         context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            NSApp.postEvent(event, atStart: false)
        }
        while let next = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) { NSApp.sendEvent(next) }
    }

    func testTheButtonShowsUnderThePointerAndCopiesTheCodeAsWritten() async throws {
        let code = "func area(of side: Int) -> Int {\n\treturn side * side  // - [ ] #todo ==x== $a$\n\n}\n"
        let shown = Shown()
        let clock = ManualClock()
        let copying = ReadingCodeCopying(copy: { text in shown.copies.append(text) }, clock: clock)
        let window = show("Before.\n\n```swift\n\(code)\n```\n\nAfter.", in: shown, copying: copying)
        try await waitUntil("the block is drawn") { window.layoutIfNeeded(); return self.pointerView(in: window.contentView) != nil && shown.height > 100 }
        let pointerView = try XCTUnwrap(pointerView(in: window.contentView))
        let height = shown.height

        try clickButton(of: pointerView, in: window)
        XCTAssertEqual(shown.copies, [], "Without the pointer over the block, its corner has no button.")

        try movePointer(over: pointerView, isInside: true)
        try await waitUntil("the button copies") {
            window.layoutIfNeeded()
            if shown.copies.isEmpty { try self.clickButton(of: pointerView, in: window) }
            return !shown.copies.isEmpty
        }
        XCTAssertEqual(Set(shown.copies), [code], "The code without its fences, its empty last line kept.")
        XCTAssertEqual(shown.height, height, "The button takes no room.")

        // The loop above may click more than once before the button's action runs; now that it shows, one click is one copy.
        try await clock.awaitPendingSleepers()
        let formerCopyCount = shown.copies.count
        try clickButton(of: pointerView, in: window)
        try await waitUntil("the button copies again") { window.layoutIfNeeded(); return shown.copies.count > formerCopyCount }

        // The checkmark's wait ends with the button.
        try await clock.awaitPendingSleepers()
        XCTAssertEqual(shown.copies.count, formerCopyCount + 1)
        try movePointer(over: pointerView, isInside: false)
        try await waitUntil("the button is gone") { window.layoutIfNeeded(); return clock.pendingSleepCount == 0 }
        try clickButton(of: pointerView, in: window)
        XCTAssertEqual(shown.copies.count, formerCopyCount + 1, "The button goes with the pointer.")
    }

    func testACodeBlockInAListIsCopiedWithoutTheListsMarkerAndIndentation() async throws {
        let shown = Shown()
        let window = show("- Item\n\n  ```\n  first\n    second\n  ```\n", in: shown, copying: ReadingCodeCopying(copy: { text in shown.copies.append(text) }, clock: ManualClock()))
        try await waitUntil("the block is drawn") { window.layoutIfNeeded(); return self.pointerView(in: window.contentView) != nil && shown.height > 50 }
        let pointerView = try XCTUnwrap(pointerView(in: window.contentView))
        try movePointer(over: pointerView, isInside: true)
        try await waitUntil("the button copies") {
            window.layoutIfNeeded()
            if shown.copies.isEmpty { try self.clickButton(of: pointerView, in: window) }
            return !shown.copies.isEmpty
        }
        XCTAssertEqual(Set(shown.copies), ["first\n  second"])
    }

    /// On the iPhone and the iPad the button is always there: the end of a long first line scrolls out from under it.
    func testTheCodeBesideAButtonThatAlwaysShowsScrollsClearOfIt() {
        let buttonWidth = CodeBlockCorner.buttonInset + ReadingCodeCopyButton.drawnSide
        XCTAssertGreaterThan(CodeBlockTrailingRoom.points(hasLanguage: false, showsButtonAlways: true), buttonWidth)
        XCTAssertEqual(CodeBlockTrailingRoom.points(hasLanguage: true, showsButtonAlways: true), 14, "Under its language, the code starts below the button.")
        XCTAssertEqual(CodeBlockTrailingRoom.points(hasLanguage: false, showsButtonAlways: false), 14)
    }

    func testCodeBlocksElsewhereHaveNoButtonAndNothingFollowsThePointer() async throws {
        let shown = Shown()
        let window = show("```swift\nlet side = 1\n```", in: shown, copying: nil)
        try await waitUntil("the block is drawn") { window.layoutIfNeeded(); return shown.height > 30 }
        XCTAssertNil(pointerView(in: window.contentView))
    }
}
#endif
