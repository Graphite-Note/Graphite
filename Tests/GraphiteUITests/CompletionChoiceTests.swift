/**
 * File: CompletionChoiceTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A suggestion chosen while its edits take a moment: the list stays until they are in the note, a second choice
 *              changes nothing, and Escape takes the choice back; and on the Mac the height of its rows, and a list scrolled by hand.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */
#if os(macOS)
import AppKit
import SwiftUI
#endif
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class CompletionChoiceTests: XCTestCase {
    /// Holds a choice's edits back until the test lets them through.
    @MainActor private final class Gate {
        private var continuation: CheckedContinuation<Void, Never>?
        private(set) var askedCount = 0
        func wait() async {
            askedCount += 1
            await withCheckedContinuation { continuation in self.continuation = continuation }
        }
        func open() { continuation?.resume(); continuation = nil }
    }

    private func listedModel(_ gate: Gate) async throws -> CompletionModel {
        let model = CompletionModel()
        model.provider = { _ in
            [CompletionItem(id: "project", title: "#project", systemImage: "number") { context in
                await gate.wait()
                guard case .tag(_, let replacementRange) = context else { return [] }
                return [MarkdownTextEdit(range: replacementRange, replacement: "project ", selectionAfter: NSRange(location: 14, length: 0))]
            }]
        }
        model.update(context: LinkCompletion.context(in: "Note #pro" as NSString, cursor: 9), caretRect: .zero)
        try await waitUntil { model.isVisible }
        return model
    }

    func testTheListStaysUntilTheEditIsInTheNoteAndASecondReturnChoosesNothing() async throws {
        let gate = Gate()
        let model = try await listedModel(gate)
        var editCount = 0
        model.performEdits = { _ in editCount += 1; return true }
        model.accept()
        model.accept()
        try await waitUntil { gate.askedCount == 1 }
        XCTAssertTrue(model.isVisible, "Nothing is written yet.")
        gate.open()
        try await waitUntil { !model.isVisible }
        XCTAssertEqual(editCount, 1)
        XCTAssertEqual(gate.askedCount, 1)
    }

    func testEscapeWhileTheEditIsPreparedWritesNothing() async throws {
        let gate = Gate()
        let model = try await listedModel(gate)
        var editCount = 0
        model.performEdits = { _ in editCount += 1; return true }
        model.accept()
        try await waitUntil { gate.askedCount == 1 }
        model.dismiss()
        XCTAssertFalse(model.isVisible)
        gate.open()
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(editCount, 0)
    }

    #if os(macOS)
    func testTheMacsRowsAreAsTallAsAMenus() {
        let placement = CompletionPopupPlacement(caret: CGRect(x: 100, y: 100, width: 1, height: 20), paneSize: CGSize(width: 900, height: 700), itemCount: 4,
                                                 rowHeight: CompletionPopupPlacement.deviceRowHeight)
        XCTAssertEqual(placement.frame.height, 4 * 28 + CompletionPopupPlacement.padding)
    }

    func testAListScrolledByHandShowsTheChosenRowAgainAsTypingGoesOn() async throws {
        let model = CompletionModel()
        model.provider = { context in
            guard case .tag(let query, _) = context else { return [] }
            return (0..<40).map { index in
                CompletionItem(id: "\(query)-\(index)", title: "#\(query)-\(index)", systemImage: "number") { _ in [] }
            }
        }
        model.update(context: LinkCompletion.context(in: "Note #pr" as NSString, cursor: 8), caretRect: .zero)
        try await waitUntil("the first suggestions are listed") { model.isVisible }

        let height: CGFloat = 200
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: CompletionPopup.width, height: height), styleMask: [.titled], backing: .buffered,
                              defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: CompletionPopup(model: model, height: height))
        window.showInvisibly()
        var list: NSScrollView?
        try await waitUntil("the list can scroll") {
            window.contentView?.layoutSubtreeIfNeeded()
            list = Self.firstScrollView(in: window.contentView)
            return (list?.documentView?.frame.height ?? 0) > 2 * height
        }
        let scrollView = try XCTUnwrap(list)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 400))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        await ManualClock.letResumedTasksRun()
        XCTAssertGreaterThan(scrollView.contentView.bounds.minY, 300, "The list is scrolled by hand.")

        model.update(context: LinkCompletion.context(in: "Note #pro" as NSString, cursor: 9), caretRect: .zero)
        try await waitUntil("the newer suggestions are listed") { model.items.first?.id == "pro-0" }
        try await waitUntil("the chosen row, the first, is in view") {
            window.contentView?.layoutSubtreeIfNeeded()
            return scrollView.contentView.bounds.minY < CompletionPopupPlacement.pointerRowHeight / 2
        }
        XCTAssertEqual(model.selectedIndex, 0)
    }

    private static func firstScrollView(in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        if let scrollView = view as? NSScrollView { return scrollView }
        for subview in view.subviews { if let found = firstScrollView(in: subview) { return found } }
        return nil
    }
    #endif
}
