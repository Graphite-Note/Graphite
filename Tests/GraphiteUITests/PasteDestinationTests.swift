/**
 * File: PasteDestinationTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A paste that is read only after its note's editor left the screen goes into that note and its file, on
 *              its place, never into the note shown since; where the note changed elsewhere, the person is told.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PasteDestinationTests: XCTestCase {
    private var vault: URL!
    private var store: VaultStore!
    private var openNotes: OpenNoteFiles!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "PasteDestinationVault", files: ["Pasted.md": "Before after.\n", "Other.md": "Another note.\n"], for: self).root
        store = VaultStore(root: vault)
        openNotes = OpenNoteFiles()
    }

    private func openNote(_ name: String) async throws -> MarkdownSession {
        let path = try VaultPath(name)
        return try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, openNotes: openNotes, didSave: { _ in })
    }

    private func fileText(_ name: String) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(name), encoding: .utf8)
    }

    /// The person pasted a large page, then opened another note in the same tab: the page was lost without a word.
    func testAPasteReadAfterItsNoteWasLeftGoesIntoThatNoteAndItsFile() async throws {
        let pastedNote = try await openNote("Pasted.md")
        let destination = PasteDestination(session: pastedNote, actions: EditorActions())
        XCTAssertTrue(destination.isLeft(by: nil))
        let noteShownSince = try await openNote("Other.md")
        noteShownSince.isEditorAttached = true

        await destination.insert("**page** ", at: NSRange(location: 7, length: 0))

        XCTAssertEqual(try fileText("Pasted.md"), "Before **page** after.\n")
        XCTAssertEqual(try fileText("Other.md"), "Another note.\n")
        XCTAssertEqual(noteShownSince.text, "Another note.\n")
        XCTAssertNil(noteShownSince.pendingInsertion)
    }

    /// The note was opened again and written in before the page was read: both keep their place, in the editor of the note.
    func testAPasteFollowsItsPlaceInANoteOpenedAgainAndWrittenIn() async throws {
        let pastedNote = try await openNote("Pasted.md")
        let destination = PasteDestination(session: pastedNote, actions: EditorActions())
        let openedAgain = try await openNote("Pasted.md")
        openedAgain.text = "Typed. Before after.\n"

        await destination.insert("**page** ", at: NSRange(location: 7, length: 0))

        XCTAssertEqual(openedAgain.text, "Typed. Before **page** after.\n")
        XCTAssertEqual(try fileText("Pasted.md"), "Typed. Before **page** after.\n")
    }

    func testAFileChangedElsewhereSinceKeepsThatChange() async throws {
        let pastedNote = try await openNote("Pasted.md")
        let destination = PasteDestination(session: pastedNote, actions: EditorActions())
        try Data("From elsewhere. Before after.\n".utf8).write(to: vault.appendingPathComponent("Pasted.md"))

        await destination.insert("**page** ", at: NSRange(location: 7, length: 0))

        XCTAssertEqual(try fileText("Pasted.md"), "From elsewhere. Before **page** after.\n")
    }

    func testANoteDeletedSinceTakesNothingAndThePersonIsTold() async throws {
        let pastedNote = try await openNote("Pasted.md")
        var problem: (any Error)?
        var actions = EditorActions()
        actions.reportProblem = { error in problem = error }
        let destination = PasteDestination(session: pastedNote, actions: actions)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Pasted.md"))

        await destination.insert("**page** ", at: NSRange(location: 7, length: 0))

        XCTAssertEqual(problem as? PastedTextProblem, .noteUnavailable(name: "Pasted"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Pasted.md").path))
    }

    /// A picture's place is that of the paste, past what was typed before the note was left.
    func testAPictureAsksForItsPlaceInTheNoteAsItIsNow() async throws {
        let pastedNote = try await openNote("Pasted.md")
        var linkedPlaces: [NSRange] = []
        var actions = EditorActions()
        actions.insertLinkToVaultFile = { _, range in linkedPlaces.append(range) }
        let destination = PasteDestination(session: pastedNote, actions: actions)
        pastedNote.text = "Typed. Before after.\n"

        destination.insertLink(to: try VaultPath("Other.md"), at: NSRange(location: 7, length: 0))

        XCTAssertEqual(linkedPlaces, [NSRange(location: 14, length: 0)])
    }

    /// ⌘V twice, and the note left before either was read: the second went in before the first.
    func testSeveralPastesAtOnePlaceKeepTheirOrder() async throws {
        let pastedNote = try await openNote("Pasted.md")
        let place = NSRange(location: 7, length: 0)
        let destinations = [PasteDestination(session: pastedNote, actions: EditorActions()), PasteDestination(session: pastedNote, actions: EditorActions())]

        await destinations[0].insert("one ", at: place)
        await destinations[1].insert("two ", at: place)

        XCTAssertEqual(try fileText("Pasted.md"), "Before one two after.\n")
    }

    /// Another device dated the note and added a line at its end: the paste went to the cursor, wherever that was.
    func testAPasteFindsItsPlaceBetweenTwoChanges() async throws {
        let pastedNote = try await openNote("Pasted.md")
        let destination = PasteDestination(session: pastedNote, actions: EditorActions())
        pastedNote.selection = NSRange(location: 2, length: 0)
        try Data("Dated. Before after.\nAdded\n".utf8).write(to: vault.appendingPathComponent("Pasted.md"))

        await destination.insert("page", at: NSRange(location: 7, length: 5))

        XCTAssertEqual(try fileText("Pasted.md"), "Dated. Before page.\nAdded\n")
    }

    /// What was selected and has changed since is nobody's to replace.
    func testAPasteLeavesSelectedTextThatChangedSince() async throws {
        let pastedNote = try await openNote("Pasted.md")

        pastedNote.text = "Dated. Before AFTER.\n"

        XCTAssertEqual(pastedNote.placeOfPaste(at: NSRange(location: 7, length: 5), chosenIn: "Before after.\n"), NSRange(location: 19, length: 0))
    }

    /// The person is back in the note, writing at its end: the cursor went to the paste, and the next key with it.
    func testAPasteReadLateLeavesTheCursorOfAnEditorThatShowsTheNoteAgain() async throws {
        let pastedNote = try await openNote("Pasted.md")
        let destination = PasteDestination(session: pastedNote, actions: EditorActions())
        pastedNote.isEditorAttached = true
        pastedNote.selection = NSRange(location: 14, length: 0)

        await destination.insert("page ", at: NSRange(location: 7, length: 0))

        let insertion = try XCTUnwrap(pastedNote.pendingInsertion)
        XCTAssertEqual(insertion.range, NSRange(location: 7, length: 0))
        XCTAssertEqual(insertion.selectionAfter, NSRange(location: 19, length: 0))
    }
}
