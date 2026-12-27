/**
 * File: ReadingTextTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: When the reading view is given a text typed in another place of the note.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Each letter typed in one half of a split updated the pane and every paragraph of the same note read in the other half,
/// which draws the text only once typing pauses.
@MainActor
final class ReadingTextTests: XCTestCase {
    func testALetterTypedElsewhereWaitsForThePauseAndOnlyTheLastTextIsShown() async throws {
        let clock = ManualClock(), readingText = ReadingText(ExactText("A"), clock: clock)
        for typed in ["Ab", "Abc", "Abcd"] {
            readingText.showOnceTypingPauses(ExactText(typed))
            try await waitUntil("the wait for a pause") { clock.pendingSleepDurations == [ReadingText.typingPause] }
            clock.advance(by: ReadingText.typingPause - .milliseconds(1))
            XCTAssertEqual(readingText.text.string, "A")
        }
        clock.advance(by: .milliseconds(1))
        try await waitUntil("the text once typing paused") { readingText.text.string == "Abcd" }
        XCTAssertEqual(clock.pendingSleepCount, 0)
    }

    func testATextShownAtOnceTakesThePlaceOfOneThatWaits() async throws {
        let clock = ManualClock(), readingText = ReadingText(ExactText("A"), clock: clock)
        readingText.showOnceTypingPauses(ExactText("Ab"))
        try await waitUntil("the wait for a pause") { clock.pendingSleepCount == 1 }
        readingText.show(ExactText("A task ticked"))
        XCTAssertEqual(readingText.text.string, "A task ticked")
        try await waitUntil("the end of the wait") { clock.pendingSleepCount == 0 }
        clock.advance(by: ReadingText.typingPause)
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(readingText.text.string, "A task ticked")
    }

    /// The same note twice, as on both sides of a split: `written` is typed in, `read` is in the reading view.
    func testOnlyANoteBeingReadWaitsAndItsOwnChangesDoNot() async throws {
        let vault = try TemporaryVault.make(prefix: "ReadingText", for: self), path = try VaultPath("Shopping.md")
        try vault.writeFile("Shopping.md", text: "- [ ] Bread\n")
        let store = VaultStore(root: vault.root), openNotes = OpenNoteFiles(), snapshot = try await store.read(path)
        let written = try MarkdownSession(path: path, snapshot: snapshot, store: store, openNotes: openNotes, didSave: { _ in })
        let read = try MarkdownSession(path: path, snapshot: snapshot, store: store, openNotes: openNotes, didSave: { _ in })

        written.text += "- [ ] Milk\n"
        XCTAssertEqual(written.readingText.text.string, written.text)
        XCTAssertEqual(read.readingText.text.string, written.text, "Not read yet: a switch to reading starts with the newest text.")

        read.viewMode = .reading
        let shownText = read.readingText.text.string
        written.text += "- [ ] Rice\n"
        XCTAssertEqual(read.text, written.text)
        XCTAssertEqual(read.readingText.text.string, shownText, "Typed in the other half: shown once typing pauses.")
        try await waitUntil("the typed text") { read.readingText.text.string == written.text }

        XCTAssertTrue(read.toggleTask(at: try XCTUnwrap(ReadingTasks.location(ofStatusAt: 3, in: read.text))))
        XCTAssertEqual(read.readingText.text.string, "- [x] Bread\n- [ ] Milk\n- [ ] Rice\n", "Ticked here: shown at once.")
    }
}
