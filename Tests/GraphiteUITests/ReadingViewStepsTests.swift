/**
 * File: ReadingViewStepsTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Edit › Undo and Redo of a task ticked in the reading view, in the history of the window that shows it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import SwiftUI
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// ⌘Z after a tick took back the last file renamed, moved or deleted, however long before, and left the tick.
@MainActor
final class ReadingViewStepsTests: XCTestCase {
    private static let tasks = "- [ ] Bread\n- [ ] Milk\n"
    private let windowHistory = UndoManager()
    private let readingView = NSObject()
    private var fileActionsTakenBack = 0

    private func readSession(text: String = tasks) async throws -> MarkdownSession {
        let vault = try TemporaryVault.make(prefix: "ReadingViewSteps", for: self), path = try VaultPath("Shopping.md")
        try vault.writeFile("Shopping.md", text: text)
        let store = VaultStore(root: vault.root)
        let session = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        session.viewMode = .reading
        windowHistory.beginUndoGrouping()
        windowHistory.registerUndo(withTarget: self) { test in test.fileActionsTakenBack += 1 }
        windowHistory.setActionName("Rename Note")
        windowHistory.endUndoGrouping()
        session.readingViewSteps.inWindow.show(in: windowHistory, by: readingView)
        return session
    }

    private func tick(_ item: String, in session: MarkdownSession) throws {
        let statusOffset = (session.text as NSString).range(of: "] " + item).location - 1
        XCTAssertTrue(session.toggleTask(at: try XCTUnwrap(ReadingTasks.location(ofStatusAt: statusOffset, in: session.text))))
    }

    /// Lets the run loop turn, as between two ticks: the window's step ends with it.
    private func waitForTheNextTurn() async {
        let turnPassed = expectation(description: "next turn")
        DispatchQueue.main.async { turnPassed.fulfill() }
        await fulfillment(of: [turnPassed], timeout: 5)
    }

    func testUndoAndRedoGoThroughTheTicksOneByOne() async throws {
        let session = try await readSession()
        try tick("Bread", in: session)
        try tick("Milk", in: session)
        let states = [Self.tasks, "- [x] Bread\n- [ ] Milk\n", "- [x] Bread\n- [x] Milk\n"]
        XCTAssertEqual(session.text, states[2])
        XCTAssertEqual(windowHistory.undoActionName, "Change Task")

        for state in states.dropLast().reversed() {
            windowHistory.undo()
            XCTAssertEqual(session.text, state)
            XCTAssertEqual(windowHistory.redoActionName, "Change Task")
        }
        XCTAssertEqual(windowHistory.undoActionName, "Rename Note", "The step before the ticks.")
        for state in states.dropFirst() {
            windowHistory.redo()
            XCTAssertEqual(session.text, state)
        }
        XCTAssertFalse(windowHistory.canRedo)
        XCTAssertEqual(fileActionsTakenBack, 0)
        try await session.save()
        XCTAssertFalse(session.hasUnsavedChanges)
    }

    func testTheTicksLeaveTheWindowWithTheReadingViewAndComeBackWithIt() async throws {
        let session = try await readSession(), steps = session.readingViewSteps.inWindow
        try tick("Bread", in: session)
        try tick("Milk", in: session)
        await waitForTheNextTurn()
        steps.isNoLongerShown(by: readingView)
        XCTAssertEqual(windowHistory.undoActionName, "Rename Note", "Nothing is undone out of sight.")
        XCTAssertEqual(session.text, "- [x] Bread\n- [x] Milk\n")

        steps.show(in: windowHistory, by: readingView)
        windowHistory.undo()
        XCTAssertEqual(session.text, "- [x] Bread\n- [ ] Milk\n", "Only the last of them.")
    }

    func testATickIsNoLongerTheNewestStepOnceTheTextWasChangedElsewhere() async throws {
        let session = try await readSession()
        try tick("Bread", in: session)
        await waitForTheNextTurn()
        session.text = "Bought today:\n" + session.text
        XCTAssertEqual(windowHistory.undoActionName, "Rename Note")
        windowHistory.undo()
        XCTAssertEqual(session.text, "Bought today:\n- [x] Bread\n- [ ] Milk\n")

        try tick("Milk", in: session)
        windowHistory.undo()
        XCTAssertEqual(session.text, "Bought today:\n- [x] Bread\n- [ ] Milk\n")
    }

    /// A highlight and other changes made from the reading view go the same way.
    func testAnotherChangeWhileReadingIsAStepWithTheNotesName() async throws {
        let session = try await readSession()
        session.request(EditorInsertion(text: "- [ ] Rice\n", range: NSRange(location: 0, length: 0)))
        XCTAssertEqual(windowHistory.undoActionName, "Change “Shopping”")
        windowHistory.undo()
        XCTAssertEqual(session.text, Self.tasks)
        session.request(EditorInsertion(text: "", range: NSRange(location: 0, length: 0)))
        XCTAssertEqual(windowHistory.undoActionName, "Rename Note", "Nothing was changed.")
    }

    #if os(macOS)
    /// The view finds the window's history itself, and leaves it as it goes.
    func testAViewInAWindowGivesItsStepsToEditUndo() async throws {
        let session = try await readSession()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        session.readingViewSteps.inWindow.isNoLongerShown(by: readingView)
        window.contentView = NSHostingView(rootView: AnyView(Text("Shopping").modifier(StepsInWindowHistoryWhileShown(steps: session.readingViewSteps.inWindow))))
        window.showInvisibly()
        let historyOfTheWindow = try XCTUnwrap(window.undoManager)
        try tick("Bread", in: session)
        try await waitUntil("the tick is in the window") { historyOfTheWindow.undoActionName == "Change Task" }
        historyOfTheWindow.undo()
        XCTAssertEqual(session.text, Self.tasks)
        historyOfTheWindow.redo()
        XCTAssertEqual(session.text, "- [x] Bread\n- [ ] Milk\n")
        window.contentView = NSHostingView(rootView: AnyView(Text("Another tab")))
        try await waitUntil("the reading view has gone") { !historyOfTheWindow.canUndo }
    }
    #endif
}
