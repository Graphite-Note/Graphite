/**
 * File: CompletionChoiceTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A suggestion chosen while its edits take a moment: the list stays until they are in the note, a second choice
 *              changes nothing, and Escape takes the choice back; and the height of its rows on the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */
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
    #endif
}
