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

    /// The property was renamed in every note without its choices, so a Status lost its groups, colours and order.
    func testAPropertyRenamedInEveryNoteKeepsItsChoices() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Task.md": "---\nstatus: Open\n---\nText\n"])
        let store = try XCTUnwrap(workspace.store)
        let statusChoices = PropertyChoiceSet.starting(style: .status, withValues: ["Open"])
        try await store.updatePropertyChoices { written in written.setChoices(statusChoices, forKey: "status") }
        try await waitUntil("the note is in the index") { try await workspace.index?.paths(withPropertyKey: "status").count == 1 }

        await workspace.renameProperty("status", to: "stage")

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try testBed.text(of: "Task.md", in: vault), "---\nstage: Open\n---\nText\n")
        let writtenChoices = try await store.propertyChoices()
        XCTAssertEqual(writtenChoices.choices(forKey: "stage"), statusChoices)
        XCTAssertEqual(workspace.propertyChoiceAccess?.choices("stage"), statusChoices, "The note's panel offers them at once.")
    }

    /// The type given in the sidebar's Properties view showed in an open note only after some file had changed.
    func testATypeGivenInTheSidebarReachesTheOpenNote() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Agent.md": "---\ncode: 007\n---\nText\n"])
        try await testBed.open("Agent.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)

        await workspace.setPropertyType(.text, forKey: "code")

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(note.declaredPropertyTypes["code"], .text)
    }

    // MARK: Links that write into a note

    func testALinkWithPrependPutsItsTextAtTheStartOfTheNoteOfThatName() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Journal/Log.md": "---\nstatus: open\n---\nFirst"])
        try await waitUntil { workspace.hasCompletedIndexScan }
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?name=Log&content=Second&prepend=true&silent=true")))
        XCTAssertNil(workspace.errorMessage)
        let text = try String(contentsOf: vault.appendingPathComponent("Journal/Log.md"), encoding: .utf8)
        XCTAssertEqual(text, "---\nstatus: open\n---\nSecond\n\nFirst")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Log.md").path), "No second note.")
    }

    /// `clipboard` is not read, so a link that asks for it carries no text; Obsidian leaves the note alone without one.
    func testALinkThatOverwritesWithoutATextLeavesTheNoteAsItIs() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": "Kept"])
        for flags in ["overwrite=true&clipboard=true", "overwrite=true", "prepend=true"] {
            await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&silent=true&\(flags)")))
            XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Log.md"), encoding: .utf8), "Kept", flags)
        }
        XCTAssertNil(workspace.errorMessage)
    }

    /// The full path names one place, and a link without a name names no note: both replaced a note of another folder.
    func testALinkThatOverwritesReplacesNoNoteItDoesNotName() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Old/Course/Log.md": "Kept", "Old/Untitled.md": "Kept", "Untitled.md": "Kept"])
        try await waitUntil { workspace.hasCompletedIndexScan }
        var wholePath = URLComponents()
        wholePath.scheme = "obsidian"
        wholePath.host = "new"
        wholePath.queryItems = [("path", vault.standardizedFileURL.resolvingSymlinksInPath().path + "/Course/Log"), ("content", "New"), ("overwrite", "true"), ("silent", "true")]
            .map { name, value in URLQueryItem(name: name, value: value) }

        await workspace.handle(try XCTUnwrap(wholePath.url))
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?content=New&overwrite=true&silent=true")))

        XCTAssertNil(workspace.errorMessage)
        for kept in ["Old/Course/Log.md", "Old/Untitled.md", "Untitled.md"] { XCTAssertEqual(try testBed.text(of: kept, in: vault), "Kept", kept) }
        XCTAssertEqual(try testBed.text(of: "Course/Log.md", in: vault), "New")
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

    /// A closed note has no Undo, and one too large for File Recovery was replaced and lost (HUNT-988).
    func testALinkThatOverwritesReplacesNoClosedNoteWhoseTextCannotBeKept() async throws {
        let largeText = String(repeating: "word ", count: FileRecoveryStore.maximumSnapshotBytes / 5 + 1)
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": largeText])
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&content=New&overwrite=true&silent=true")))
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Log.md"), encoding: .utf8), largeText)
        XCTAssertEqual(workspace.errorMessage, FileRecoveryRestoreError.linkReplacesTextThatCannotBeKept(noteName: "Log.md").errorDescription)
    }

    /// The dialog says the current version is kept as a snapshot; one too large for that was replaced and lost.
    func testRestoringOverAClosedNoteWhoseTextCannotBeKeptReplacesNothing() async throws {
        let largeText = String(repeating: "word ", count: FileRecoveryStore.maximumSnapshotBytes / 5 + 1)
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": largeText])
        let path = try VaultPath("Log.md"), fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try fileRecovery.takeSnapshot(of: "Earlier", for: path, minimumInterval: 0)
        await workspace.restore(try XCTUnwrap(try fileRecovery.snapshots(for: path).first), of: path)
        XCTAssertEqual(workspace.errorMessage, FileRecoveryRestoreError.currentVersionCannotBeKept(noteName: "Log.md").errorDescription)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Log.md"), encoding: .utf8), largeText)
    }
}
