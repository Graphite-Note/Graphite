/**
 * File: NoteLinksInspectorPartsTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: The right sidebar reads a note's outline, links, tags, footnotes and mention names away from the main
 *              thread, as it does at every switch to another note.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 22/12/2026
 */

import XCTest
import Foundation
import GraphiteCore
import Synchronization
@testable import GraphiteUI

/// The sidebar's outline of a long note took 25 to 38 ms of the main thread at every switch to it, also while the sidebar
/// was hidden (`Docs/View-switching-speed-todo.md` section 1); it is read in a detached task since 2026-11-09.
final class NoteLinksInspectorPartsTests: XCTestCase {
    private let note = """
        # Lecture
        A [[Link]] and a #course/vlsi tag.[^1]
        ## Lecture
        Text.

        [^1]: A footnote.
        """

    /// Asked from the main actor, as the sidebar's task asks, the parts are never read on the main thread.
    @MainActor
    func testTheNotesPartsAreReadOffTheMainThreadWhenTheMainActorAsks() async throws {
        let ranOnTheMainThread = Mutex<[Bool]>([])
        let parts = try await NoteLinksInspector.readParts(of: note) { text in
            ranOnTheMainThread.withLock { observations in observations.append(pthread_main_np() != 0) }
            return try NoteLinksInspector.parts(of: text)
        }
        XCTAssertEqual(ranOnTheMainThread.withLock { observations in observations }, [false])
        XCTAssertEqual(parts.outline.map(\.text), ["Lecture", "Lecture"])
        XCTAssertEqual(parts.outline.map(\.occurrence), [0, 1], "The second heading that reads the same is numbered after the first.")
    }

    func testThePartsAreTheNotesLinksTagsFootnotesAndOutline() throws {
        let parts = try NoteLinksInspector.parts(of: note)
        XCTAssertEqual(parts.outgoing, [NoteLinksInspector.OutgoingLink(target: "Link", isWiki: true)])
        XCTAssertEqual(parts.tags, ["course/vlsi"])
        XCTAssertEqual(parts.footnotes.count, 1)
        XCTAssertEqual(parts.outline.map(\.level), [1, 2])
    }

    /// HUNT-878: the links of the properties were missing from Outgoing Links.
    func testLinksOfThePropertiesAreOutgoingLinksToo() throws {
        let parts = try NoteLinksInspector.parts(of: """
            ---
            course: "[[VLSI 3|VLSI]]"
            related:
              - "[[Link]]"
              - "[sheet](C%23%20notes.pdf)"
              - https://example.com
            ---
            See [[Link]].
            """)
        XCTAssertEqual(parts.outgoing, [
            NoteLinksInspector.OutgoingLink(target: "C%23%20notes.pdf", isWiki: false), NoteLinksInspector.OutgoingLink(target: "Link", isWiki: true),
            NoteLinksInspector.OutgoingLink(target: "VLSI 3", isWiki: true),
        ])
    }

    /// Backlinks' lists of mentions look for the note's name and its aliases, which since 2026-12-03 are read in a
    /// detached task too: parsing a long note for them took 14 ms of the main thread at each opening.
    @MainActor
    func testTheMentionNamesAreTheNotesNameAndItsAliasesWithoutBlankOnes() async throws {
        let text = """
            ---
            aliases: [Lecture one, "  ", VLSI]
            ---
            # Lecture
            """
        let names = await WorkspaceModel.mentionNames(of: try VaultPath("Courses/Lecture 1.md"), text: text)
        XCTAssertEqual(names, ["Lecture 1", "Lecture one", "VLSI"])
        XCTAssertEqual(WorkspaceModel.names(of: try VaultPath("Plain.md"), inText: "No properties."), ["Plain"])
    }

    /// A note just opened is read at once, and only typing in the note whose parts are shown waits: at a switch the wait
    /// left the outline empty for a quarter of a second (seen 2026-12-12 on the Mac).
    func testOnlyTypingInTheShownNoteWaitsBeforeItsPartsAreRead() throws {
        let shown = try VaultPath("Courses/Lecture 2.md")
        XCTAssertTrue(NoteLinksInspector.waitsForTyping(readPath: shown, shownPath: shown))
        XCTAssertFalse(NoteLinksInspector.waitsForTyping(readPath: try VaultPath("Courses/Lecture 1.md"), shownPath: shown))
        XCTAssertFalse(NoteLinksInspector.waitsForTyping(readPath: nil, shownPath: shown))
    }

    /// The parts are cleared when the note's path changes, so they are read again for it even when the text is the same:
    /// after a rename, and at a switch between a note and its copy, the panels stayed empty until something was typed.
    func testThePartsAreReadAgainForARenamedNoteOrACopyWithTheSameText() throws {
        let source = NoteTextSource(path: try VaultPath("Lecture.md"), text: ExactText(note))
        XCTAssertNotEqual(source, NoteTextSource(path: try VaultPath("Lecture 1.md"), text: ExactText(note)))
        XCTAssertEqual(source, NoteTextSource(path: try VaultPath("Lecture.md"), text: ExactText(note)))
    }
}
