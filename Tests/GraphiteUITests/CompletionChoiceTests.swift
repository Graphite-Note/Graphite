/**
 * File: CompletionChoiceTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A suggestion chosen while its edits take a moment: the list stays until they are in the note, a second choice
 *              changes nothing, and Escape takes the choice back; and on the Mac the height of its rows, the row under the
 *              pointer, and a list scrolled by hand.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 25/12/2026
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

    /// The note's text under the list, whose own tracking of the pointer must not keep the pointer from the rows.
    private struct NoteText: NSViewRepresentable {
        func makeNSView(context: Context) -> NSTextView { NSTextView() }
        func updateNSView(_ textView: NSTextView, context: Context) {}
    }

    /// The row under the pointer lights up over the note, and goes out as the pointer leaves it. AppKit's tracking areas
    /// follow the real pointer, so the view that owns them is handed the events they would send.
    func testTheRowUnderThePointerLightsUpAndGoesOutAgain() async throws {
        _ = NSApplication.shared
        let model = CompletionModel()
        model.provider = { _ in
            (0..<4).map { index in CompletionItem(id: "\(index)", title: "#project\(index)", systemImage: "number") { _ in [] } }
        }
        let caret = CGRect(x: 20, y: 20, width: 1, height: 20)
        model.update(context: LinkCompletion.context(in: "Note #pro" as NSString, cursor: 9), caretRect: caret)
        try await waitUntil("the suggestions are listed") { model.isVisible }

        let paneSize = CGSize(width: 600, height: 400)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: paneSize), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let hostingView = NSHostingView(rootView: ZStack { NoteText(); CompletionPopupOverlay(model: model) }
            .frame(width: paneSize.width, height: paneSize.height))
        window.contentView = hostingView
        window.showInvisibly()

        let list = CompletionPopupPlacement(caret: caret, paneSize: paneSize, itemCount: 4, rowHeight: CompletionPopupPlacement.deviceRowHeight).frame
        // The rows stand one point apart. The point is right of the names, where only the row's fill changes.
        func point(inRow row: Int) -> CGPoint {
            let top = list.minY + CompletionPopupPlacement.padding / 2 + CGFloat(row) * (CompletionPopupPlacement.pointerRowHeight + 1)
            return CGPoint(x: list.maxX - 40, y: top + CompletionPopupPlacement.pointerRowHeight / 2)
        }
        func brightness(ofRow row: Int) throws -> CGFloat {
            hostingView.layoutSubtreeIfNeeded()
            let picture = try XCTUnwrap(hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds))
            hostingView.cacheDisplay(in: hostingView.bounds, to: picture)
            let scale = CGFloat(picture.pixelsWide) / paneSize.width
            let place = point(inRow: row)
            let color = try XCTUnwrap(picture.colorAt(x: Int(place.x * scale), y: Int(place.y * scale))?.usingColorSpace(.sRGB))
            return (color.redComponent + color.greenComponent + color.blueComponent) / 3
        }
        func movePointer(toRow row: Int) throws {
            let location = hostingView.convert(point(inRow: row), to: nil)
            let move = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            hostingView.mouseMoved(with: move)
        }
        /// The event names the tracking area by its address, as AppKit's do: SwiftUI leaves out one that names none of its own.
        func bringPointer(toRow row: Int) throws {
            let trackingArea = try XCTUnwrap(hostingView.trackingAreas.first { area in area.owner as? NSView === hostingView })
            let trackingNumber = Int(bitPattern: Unmanaged.passUnretained(trackingArea).toOpaque())
            let enter = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: hostingView.convert(point(inRow: row), to: nil), modifierFlags: [],
                                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                                             eventNumber: 0, trackingNumber: trackingNumber, userData: nil))
            hostingView.mouseEntered(with: enter)
            try movePointer(toRow: row)
        }
        var chosenRow: CGFloat = 0
        var plainRow: CGFloat = 0
        try await waitUntil("the list is drawn, its chosen row unlike the others") {
            chosenRow = try brightness(ofRow: 0)
            plainRow = try brightness(ofRow: 2)
            return abs(chosenRow - plainRow) > 0.01
        }
        XCTAssertEqual(try brightness(ofRow: 1), plainRow, accuracy: 0.004, "No row is lit before the pointer comes")

        try bringPointer(toRow: 1)
        try await waitUntil("the row under the pointer lights up") { abs(try brightness(ofRow: 1) - plainRow) > 0.01 }
        XCTAssertEqual(try brightness(ofRow: 2), plainRow, accuracy: 0.004, "Only the row under the pointer is lit")
        XCTAssertEqual(model.selectedIndex, 0, "The pointer over a row leaves the row Return takes")

        try movePointer(toRow: 2)
        try await waitUntil("the next row lights up") { abs(try brightness(ofRow: 2) - plainRow) > 0.01 }
        XCTAssertEqual(try brightness(ofRow: 1), plainRow, accuracy: 0.004, "The row the pointer left goes out")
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
