/**
 * File: WorkspaceOpenNoteWritesTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What Graphite writes into a note by itself (a captured line, a block's identifier, a link, a base's
 *              property): into the text of a note that is open, so its next save finds no conflict, and without taking
 *              a byte-order mark off a file.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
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
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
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
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }

        await workspace.renameProperty("status", to: "stage")

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try testBed.text(of: "Task.md", in: vault), "---\nstage: Open\n---\nText\n")
        let writtenChoices = try await store.propertyChoices()
        XCTAssertEqual(writtenChoices.choices(forKey: "stage"), statusChoices)
        XCTAssertEqual(workspace.propertyChoiceAccess?.choices("stage"), statusChoices, "The note's panel offers them at once.")
    }

    /// A property typed a moment before was not in the index yet, so its note kept the old name without a word.
    func testAPropertyJustTypedIsRenamedToo() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Book.md": "Text\n", "Other.md": "---\nrating: 2\n---\n"])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan }
        try await testBed.open("Book.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "---\nrating: 1\n---\nText\n"

        await workspace.renameProperty("rating", to: "score")

        XCTAssertNil(workspace.errorMessage)
        try await note.save()
        XCTAssertEqual(try testBed.text(of: "Book.md", in: vault), "---\nscore: 1\n---\nText\n")
        XCTAssertEqual(try testBed.text(of: "Other.md", in: vault), "---\nscore: 2\n---\n")
    }

    /// Only the notes read so far would be renamed, and the rest would keep the old name without a word.
    func testAPropertyIsNotRenamedBeforeTheVaultWasRead() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Book.md": "---\nrating: 1\n---\n"])
        try await waitUntil("the vault to be read") { workspace.hasCompletedIndexScan && !workspace.isIndexing }
        workspace.hasCompletedIndexScan = false

        await workspace.renameProperty("rating", to: "score")

        XCTAssertTrue(workspace.errorMessage?.contains("still reading the vault") == true)
        XCTAssertEqual(try testBed.text(of: "Book.md", in: vault), "---\nrating: 1\n---\n")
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

    /// The clipboard is read only for a note the link makes; Obsidian leaves a note alone without a text.
    func testALinkThatOverwritesWithoutATextLeavesTheNoteAsItIs() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": "Kept"])
        workspace.readClipboardText = {
            XCTFail("The clipboard is not read for a note that is there.")
            return "Secret"
        }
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

    /// What was copied last may be anything, and a link comes from outside: a page made a note of it unasked.
    func testALinkPutsTheClipboardOnlyIntoTheNoteItMakesAndOnlyOnceAllowed() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": "Kept"])
        var readCount = 0
        workspace.readClipboardText = {
            readCount += 1
            return "Copied"
        }
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&clipboard=true&append=true&silent=true")))
        XCTAssertEqual(try testBed.text(of: "Log.md", in: vault), "Kept")
        XCTAssertEqual(workspace.notice?.contains("“Log” was there already"), true, workspace.notice ?? "No notice")
        XCTAssertNil(workspace.linkClipboardQuestion, "Nothing is put in a note that is there, so nothing is asked.")

        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Inbox/Idea&clipboard=true&append=true&content=Not%20this&silent=true")))
        XCTAssertEqual(readCount, 0, "Not read before the person agreed.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Inbox").path), "Nothing is made before that.")
        let question = try XCTUnwrap(workspace.linkClipboardQuestion)
        XCTAssertEqual(question.notePlace, "Inbox/Idea")
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Shared/Other&clipboard=true&silent=true")))
        XCTAssertEqual(workspace.linkClipboardQuestion?.notePlace, "Inbox/Idea", "A second link does not change the question on screen.")

        workspace.linkClipboardQuestion = nil // As the alert does before its button's action runs.
        await question.putClipboardIntoNote()
        XCTAssertEqual(try testBed.text(of: "Inbox/Idea.md", in: vault), "Copied")
        await question.putClipboardIntoNote()
        XCTAssertEqual(try testBed.text(of: "Inbox/Idea.md", in: vault), "Copied", "A note made meanwhile is left alone.")

        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&clipboard=true&silent=true")))
        try await XCTUnwrap(workspace.linkClipboardQuestion).putClipboardIntoNote()
        XCTAssertEqual(try testBed.text(of: "Log 1.md", in: vault), "Copied", "Without a flag the link makes a note beside it.")
        XCTAssertEqual(try testBed.text(of: "Log.md", in: vault), "Kept")
        XCTAssertNil(workspace.errorMessage)
    }

    /// Two links at once both read the note, and the second was refused as a change from outside: its text was lost.
    func testLinksThatComeAtOnceAllAddTheirText() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": "Kept"])
        let links = try (1...4).map { number in try XCTUnwrap(URL(string: "obsidian://new?file=Log&append=true&silent=true&content=line\(number)")) }
        let additions = links.map { link in Task { await workspace.handle(link) } }
        for addition in additions { await addition.value }
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try testBed.text(of: "Log.md", in: vault).split(separator: "\n").sorted(), ["Kept", "line1", "line2", "line3", "line4"])
    }

    func testALinkAddsItsTextUnderAHeadingOrNowhere() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": "# Tasks\n- one\n# Ideas\n"])
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&heading=Tasks&content=-%20two&append=true&silent=true")))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try testBed.text(of: "Log.md", in: vault), "# Tasks\n- one\n- two\n# Ideas\n")

        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&heading=Missing&content=Lost&overwrite=true&silent=true")))
        XCTAssertEqual(workspace.errorMessage?.contains("no heading “Missing”"), true, workspace.errorMessage ?? "No message")
        XCTAssertEqual(try testBed.text(of: "Log.md", in: vault), "# Tasks\n- one\n- two\n# Ideas\n")

        try await waitUntil { workspace.hasCompletedIndexScan }
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Absent&heading=Tasks&content=Lost&silent=true")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Absent.md").path))
    }

    func testALinkOpensItsNoteWhereItAsks() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Start.md": "Text"])
        try await testBed.open("Start.md", in: workspace)
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Idea&paneType=tab")))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection?.rawValue, "Idea.md")
        XCTAssertNotNil(workspace.layout.tabID(showing: try VaultPath("Start.md")), "The note before stays in its tab.")
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Other&paneType=window")))
        XCTAssertNotNil(workspace.newWindowRequest)
        XCTAssertEqual(workspace.selection?.rawValue, "Idea.md")
    }

    /// `daily` opened today's note and dropped the text the link brought.
    func testADailyLinkAddsItsTextToTodaysNote() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [:])
        workspace.readClipboardText = { "Copied" }
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://daily?clipboard=true&silent=true")))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(workspace.selection, "`silent` opens nothing.")
        let names = try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasSuffix(".md") }
        let name = try XCTUnwrap(names.first)
        XCTAssertEqual(names.count, 1)
        XCTAssertFalse(try testBed.text(of: name, in: vault).contains("Copied"), "Made from its template; the clipboard waits for an answer.")
        let question = try XCTUnwrap(workspace.linkClipboardQuestion)
        workspace.linkClipboardQuestion = nil
        await question.putClipboardIntoNote()
        XCTAssertTrue(try testBed.text(of: name, in: vault).hasSuffix("Copied"), "The link made the note, so the clipboard may go into it.")

        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://daily?content=Call%20Ana&overwrite=true")))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection?.rawValue, name)
        XCTAssertTrue(try testBed.text(of: name, in: vault).hasSuffix("Copied\nCall Ana"))

        workspace.readClipboardText = { "Secret" }
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://daily?clipboard=true")))
        XCTAssertNil(workspace.linkClipboardQuestion)
        XCTAssertFalse(try testBed.text(of: name, in: vault).contains("Secret"))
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

    /// "Recreate this note" made no file while the note's tab was still open: the tab's save expected the version deleted.
    func testRestoringADeletedNoteStillOpenInItsTabMakesTheFileAgain() async throws {
        for restoredText in ["As it was.", "Now."] {
            let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lectures/Log.md": "Now."])
            let path = try VaultPath("Lectures/Log.md"), fileRecovery = try XCTUnwrap(workspace.fileRecovery)
            try await testBed.open(path.rawValue, in: workspace)
            let note = try XCTUnwrap(workspace.markdownSession)
            try fileRecovery.takeSnapshot(of: restoredText, for: path, minimumInterval: 0)
            let snapshot = try XCTUnwrap(try fileRecovery.snapshots(for: path).first)
            try FileManager.default.removeItem(at: vault.appendingPathComponent("Lectures"))
            await note.checkExternalChange()
            XCTAssertNotNil(note.errorMessage, "The tab says the file cannot be opened.")

            await workspace.restore(snapshot, of: path)

            XCTAssertNil(workspace.errorMessage)
            XCTAssertNil(note.errorMessage)
            XCTAssertEqual(try testBed.text(of: path.rawValue, in: vault), restoredText)
            XCTAssertEqual(note.text, restoredText)
            try await assertTypingGoesOnWithoutConflict(in: note, vault: vault)
        }
    }

    /// What was typed after the deletion is kept as a copy, and does not stand in the restored note's way.
    func testRestoringADeletedNoteOverUnsavedTextKeepsThatTextAsACopy() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": "Now."])
        let path = try VaultPath("Log.md"), fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try await testBed.open(path.rawValue, in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        try fileRecovery.takeSnapshot(of: "Earlier.", for: path, minimumInterval: 0)
        let snapshot = try XCTUnwrap(try fileRecovery.snapshots(for: path).first)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Log.md"))
        note.text = "Now. Typed since."
        try? await note.save() // Refused: the file is gone.
        XCTAssertTrue(note.hasExternalConflict)

        await workspace.restore(snapshot, of: path)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try testBed.text(of: "Log.md", in: vault), "Earlier.")
        XCTAssertTrue(try fileRecovery.snapshots(for: path).contains { copy in try fileRecovery.text(of: copy) == "Now. Typed since." })
        try await assertTypingGoesOnWithoutConflict(in: note, vault: vault)
    }

    /// A copy names the folder as it was spelled then: the note made again is listed and found under the folder's name now.
    func testADeletedNoteOfAFolderWithOtherCapitalsIsMadeAgainUnderTheFoldersName() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lectures/Plan.md": "Plan."])
        // On a disk that tells capitals apart, the copy is of a note in another folder.
        let isSameFolder = FileManager.default.fileExists(atPath: vault.appendingPathComponent("lectures").path)
        let expectedPath = isSameFolder ? "Lectures/Log.md" : "lectures/Log.md"
        let copiedPath = try VaultPath("lectures/Log.md"), fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try fileRecovery.takeSnapshot(of: "Earlier.", for: copiedPath, minimumInterval: 0)

        await workspace.restore(try XCTUnwrap(try fileRecovery.snapshots(for: copiedPath).first), of: copiedPath)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection?.rawValue, expectedPath)
        XCTAssertEqual(try testBed.text(of: expectedPath, in: vault), "Earlier.")
    }

    /// Each move of the copies ran by itself: a later one could look before the one before it had brought them.
    func testCopiesFollowANoteRenamedSeveralTimesInARow() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [:])
        let fileRecovery = try XCTUnwrap(workspace.fileRecovery), names = (0...12).map { number in "Name \(number).md" }
        let paths = try names.map { name in try VaultPath(name) }
        for number in 0..<20 { try fileRecovery.takeSnapshot(of: "Version \(number)", for: paths[0], minimumInterval: 0) }

        for (oldPath, newPath) in zip(paths, paths.dropFirst()) { workspace.followMoveInNavigation(from: oldPath, to: newPath) }
        await workspace.latestRecoveryWork?.value

        XCTAssertEqual(try fileRecovery.recoverableNotes().map(\.path), [paths[12]])
        XCTAssertEqual(try fileRecovery.snapshots(for: paths[12]).count, 20)
    }

    /// In the reading view Undo does not bring the replaced text back, so a text too large for a copy stays.
    func testRestoringOverAnOpenNoteWithoutAnEditorKeepsATextTooLargeToCopy() async throws {
        let largeText = String(repeating: "word ", count: FileRecoveryStore.maximumSnapshotBytes / 5 + 1)
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Log.md": largeText])
        let path = try VaultPath("Log.md"), fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try await testBed.open("Log.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        try fileRecovery.takeSnapshot(of: "Earlier", for: path, minimumInterval: 0)

        await workspace.restore(try XCTUnwrap(try fileRecovery.snapshots(for: path).first), of: path)

        XCTAssertEqual(workspace.errorMessage, FileRecoveryRestoreError.currentVersionCannotBeKept(noteName: "Log.md").errorDescription)
        XCTAssertEqual(note.text, largeText)
    }

    /// Copies kept under a name whose capitals were changed while Graphite was closed belong to the same file.
    func testRestoringACopyUnderOtherCapitalsGoesIntoTheOpenNote() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "Now."])
        // A disk that tells capitals apart has no such file: the copy is then of a deleted one, made again under its own name.
        let isSameFile = FileManager.default.fileExists(atPath: vault.appendingPathComponent("lecture.md").path)
        let restoredName = isSameFile ? "Lecture.md" : "lecture.md"
        try await testBed.open("Lecture.md", in: workspace)
        let copiedPath = try VaultPath("lecture.md"), fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try fileRecovery.takeSnapshot(of: "Earlier.", for: copiedPath, minimumInterval: 0)

        await workspace.restore(try XCTUnwrap(try fileRecovery.snapshots(for: copiedPath).first), of: copiedPath)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection?.rawValue, restoredName)
        let note = try XCTUnwrap(workspace.markdownSession)
        XCTAssertEqual(note.text, "Earlier.")
        try await note.save()
        XCTAssertEqual(try testBed.text(of: restoredName, in: vault), "Earlier.")
    }
}
