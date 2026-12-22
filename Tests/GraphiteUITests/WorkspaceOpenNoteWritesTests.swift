/**
 * File: WorkspaceOpenNoteWritesTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What Graphite writes into a note by itself (a captured line, a block's identifier, a link, a base's
 *              property): into the text of a note that is open, so its next save finds no conflict, and without taking
 *              a byte-order mark off a file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class WorkspaceOpenNoteWritesTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private let byteOrderMark = Data([0xEF, 0xBB, 0xBF])

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private func noon(of dayOfMonth: Int) throws -> Date {
        try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: dayOfMonth, hour: 12)))
    }

    /// Types into the note and saves it, as its editor does later.
    private func assertTypingGoesOnWithoutConflict(in note: MarkdownSession, vault: URL, file: StaticString = #filePath, line: UInt = #line) async throws {
        note.text += "Typed later.\n"
        try await note.save()
        XCTAssertFalse(note.hasExternalConflict, file: file, line: line)
        XCTAssertEqual(try testBed.text(of: note.path.rawValue, in: vault), note.text, file: file, line: line)
    }

    // MARK: Daily notes

    func testALineCapturedWhileTodaysNoteIsOpenGoesIntoItsText() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["2026-11-01.md": "# Day\n"])
        workspace.setCorePluginEnabled(.dailyNotes, true)
        try await testBed.open("2026-11-01.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "# Day\nTyped just now"

        let date = try noon(of: 1)
        let isCaptured = await workspace.captureIntoTodaysNote("Call the library", on: date)

        XCTAssertTrue(isCaptured)
        let capturedLine = try XCTUnwrap(DailyNoteCapture.line(for: "Call the library", at: date, timeFormat: workspace.templateSettings.timeFormat))
        XCTAssertEqual(note.text, "# Day\nTyped just now\n" + capturedLine + "\n")
        XCTAssertEqual(try testBed.text(of: "2026-11-01.md", in: vault), note.text)
        try await assertTypingGoesOnWithoutConflict(in: note, vault: vault)
    }

    func testDailyNotePressedTwiceOpensTheNoteWithoutAConflict() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [:])
        let date = try noon(of: 1)
        let firstPress = Task { await workspace.openDailyNote(for: date) }
        let secondPress = Task { await workspace.openDailyNote(for: date) }
        await firstPress.value
        await secondPress.value
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.markdownSession?.path.rawValue, "2026-11-01.md")
    }

    // MARK: Links and blocks

    func testABlockIdentifierForANoteOpenInAnotherTabGoesIntoItsText() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Other.md": "First paragraph\n", "Note.md": "Text\n"])
        try await testBed.open("Other.md", in: workspace)
        let otherNote = try XCTUnwrap(workspace.markdownSession)
        try await testBed.open("Note.md", in: workspace, placement: .newTab)

        let block = try XCTUnwrap(NoteBlocks.blocks(in: otherNote.text).first)
        try await workspace.addBlockIdentifier(NoteBlocks.addingIdentifier("abc123", to: block, in: otherNote.text), to: otherNote.path,
                                               expectingText: otherNote.text)

        XCTAssertTrue(otherNote.text.contains("^abc123"), otherNote.text)
        XCTAssertEqual(try testBed.text(of: "Other.md", in: vault), otherNote.text)
        try await assertTypingGoesOnWithoutConflict(in: otherNote, vault: vault)
    }

    func testAMentionLinkedInANoteOfAnotherTabIsSaved() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Other.md": "I wrote Target here.\n", "Target.md": "Text\n"])
        try await testBed.open("Other.md", in: workspace)
        try await testBed.open("Target.md", in: workspace, placement: .newTab)
        let match = SearchMatch(excerpt: "I wrote Target here.", highlightedRanges: [8..<14], location: 8, length: 6)
        let isLinked = await workspace.linkMention(match, in: try VaultPath("Other.md"), to: try VaultPath("Target.md"))
        XCTAssertTrue(isLinked)
        XCTAssertEqual(try testBed.text(of: "Other.md", in: vault), "I wrote [[Target]] here.\n")
    }

    // MARK: Bases

    func testAPropertySetFromABaseTakesInWhatWasJustTypedInTheNote() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Dune.md": "---\nrating: 4\n---\nText\n", "Books.base": "views:\n  - type: table\n    name: Table\n"])
        workspace.setCorePluginEnabled(.bases, true)
        try await testBed.open("Dune.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text += "Typed just now.\n"

        let basePath = try VaultPath("Books.base")
        let model = BaseDocumentModel(source: .file(basePath), contextPath: basePath, store: try XCTUnwrap(workspace.store),
                                      index: try XCTUnwrap(workspace.index))
        model.saveOpenNote = try XCTUnwrap(workspace.baseNoteServices).saveOpenNote
        let isSet = await model.setProperty(.note("rating"), of: note.path, to: .number(5))
        XCTAssertTrue(isSet, model.actionErrorMessage ?? "")
        await workspace.checkOpenDocumentsForExternalChanges()

        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertEqual(note.text, "---\nrating: 5\n---\nText\nTyped just now.\n")
        try await assertTypingGoesOnWithoutConflict(in: note, vault: vault)
    }

    // MARK: Another vault opened meanwhile

    /// A property renamed in every note while another vault opens: a note of the same name there is left alone, and the
    /// notes left behind are renamed in their files.
    func testAPropertyRenamedWhileTheVaultIsSwitchedLeavesTheNextVaultsNotesAlone() async throws {
        let (workspace, university) = try await testBed.openedWorkspace(files: [
            "First.md": "---\nrating: 1\n---\nText\n", "Reading list.md": "---\nrating: 2\n---\nUniversity\n"
        ])
        let home = try testBed.makeVault(files: ["Reading list.md": "---\nrating: 3\n---\nHome\n"])
        try await waitUntil("both notes are in the index") { try await workspace.index?.paths(withPropertyKey: "rating").count == 2 }
        let readStarted = expectation(description: "The first note is being read")
        readStarted.assertForOverFulfill = false
        let presenter = PausingNotePresenter(location: university.appendingPathComponent("First.md"), readStarted: readStarted)
        NSFileCoordinator.addFilePresenter(presenter)
        defer { presenter.resumeRead(); NSFileCoordinator.removeFilePresenter(presenter) }

        let renaming = Task { await workspace.renameProperty("rating", to: "score") }
        await fulfillment(of: [readStarted], timeout: 5)
        try await workspace.openFolderAsVault(home)
        try await testBed.open("Reading list.md", in: workspace)
        presenter.resumeRead()
        await renaming.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.markdownSession?.text, "---\nrating: 3\n---\nHome\n")
        XCTAssertEqual(try testBed.text(of: "Reading list.md", in: home), "---\nrating: 3\n---\nHome\n")
        XCTAssertEqual(try testBed.text(of: "First.md", in: university), "---\nscore: 1\n---\nText\n")
        XCTAssertEqual(try testBed.text(of: "Reading list.md", in: university), "---\nscore: 2\n---\nUniversity\n")
    }

    // MARK: The byte-order mark

    func testALinkThatAppendsToANoteKeepsItsByteOrderMark() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [:])
        let location = vault.appendingPathComponent("Log.md")
        try (byteOrderMark + Data("First".utf8)).write(to: location)
        await workspace.handle(try XCTUnwrap(URL(string: "graphite://new?file=Log&content=Second&append=true&silent=true")))
        XCTAssertNil(workspace.errorMessage)
        let savedData = try Data(contentsOf: location)
        XCTAssertEqual(savedData.prefix(3), byteOrderMark)
        XCTAssertTrue(String(decoding: savedData, as: UTF8.self).contains("Second"))
    }

    func testRestoringASnapshotOfAClosedNoteKeepsTheFilesByteOrderMark() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [:])
        let location = vault.appendingPathComponent("Log.md"), path = try VaultPath("Log.md")
        try (byteOrderMark + Data("Now".utf8)).write(to: location)
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try fileRecovery.takeSnapshot(of: "Earlier", for: path, minimumInterval: 0)
        await workspace.restore(try XCTUnwrap(try fileRecovery.snapshots(for: path).first), of: path)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try Data(contentsOf: location), byteOrderMark + Data("Earlier".utf8))
    }
}
