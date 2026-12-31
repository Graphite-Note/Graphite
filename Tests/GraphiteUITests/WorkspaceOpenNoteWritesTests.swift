/**
 * File: WorkspaceOpenNoteWritesTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: What Graphite writes into a note by itself (a captured line, a block's identifier, a link, a base's
 *              property): into the text of a note that is open, so its next save finds no conflict, and without taking
 *              a byte-order mark off a file.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 31/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteApple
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

    /// Adds the line as the shortcut does, with `vault` as the vault opened last.
    private func addByShortcut(_ text: String, to vault: URL, openNotes: OpenNoteFiles, date: Date) async throws -> TodaysNoteShortcut.Outcome {
        let defaults = try IsolatedDeviceState.make(prefix: "WorkspaceOpenNoteWritesTests", for: self).preferences
        var vaults = VaultList()
        vaults.recordOpening(name: "Study", location: try VaultLocator.location(forPickedFolder: vault), path: vault.path, at: .now)
        defaults.set(try JSONEncoder().encode(vaults), forKey: "GraphiteKnownVaults")
        return try await TodaysNoteShortcut.add(text, defaults: defaults, openNotes: openNotes, date: date)
    }

    /// The line is in the open note only, and the shortcut said it was added and nothing more.
    func testTheShortcutSaysThatTheOpenNoteCouldNotBeSaved() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["2026-11-01.md": "# Day\n"])
        try await testBed.open("2026-11-01.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: vault.path)
        defer { XCTAssertNoThrow(try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: vault.path)) }

        let outcome = try await addByShortcut("Milk", to: vault, openNotes: workspace.processServices.openNotes, date: try noon(of: 1))

        XCTAssertTrue(note.text.hasSuffix(" Milk\n"), note.text)
        XCTAssertNotNil(note.errorMessage)
        XCTAssertFalse(outcome.isSaved)
        XCTAssertEqual(outcome.confirmation(adding: "Milk"),
                       "Added “Milk” to 2026-11-01 in Study. Graphite could not save the note yet. Open it to see why.")
    }

    /// The shortcut wrote the file under the note, and the words just typed became a question about two versions.
    func testTheShortcutsLineGoesIntoTodaysNoteThatIsOpen() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["2026-11-01.md": "# Day\n"])
        try await testBed.open("2026-11-01.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "# Day\nTyped just now"

        let outcome = try await addByShortcut("Call the library", to: vault, openNotes: workspace.processServices.openNotes, date: try noon(of: 1))

        XCTAssertEqual(outcome, TodaysNoteShortcut.Outcome(vaultName: "Study", noteName: "2026-11-01"))
        XCTAssertTrue(note.text.hasPrefix("# Day\nTyped just now\n- "), note.text)
        XCTAssertTrue(note.text.hasSuffix(" Call the library\n"), note.text)
        XCTAssertEqual(try testBed.text(of: "2026-11-01.md", in: vault), note.text)
        await note.checkExternalChange()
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

    /// The note beside took the cursor to the new link or `^id`, away from the words last written there.
    func testALinkMadeInTheNoteBesideLeavesItsCursorWhereItIs() async throws {
        let otherText = "I wrote Target here.\n\nWords being written.\n"
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Other.md": otherText, "Target.md": "Text\n"])
        try await testBed.open("Other.md", in: workspace)
        let otherNote = try XCTUnwrap(workspace.markdownSession)
        otherNote.selection = (otherText as NSString).range(of: "being")
        try await testBed.open("Target.md", in: workspace, placement: .newTab)

        let match = SearchMatch(excerpt: "I wrote Target here.", highlightedRanges: [8..<14], location: 8, length: 6)
        let isLinked = await workspace.linkMention(match, in: otherNote.path, to: try VaultPath("Target.md"))
        XCTAssertTrue(isLinked)
        XCTAssertEqual((otherNote.text as NSString).substring(with: otherNote.selection), "being")

        let block = try XCTUnwrap(NoteBlocks.blocks(in: otherNote.text).first)
        try await workspace.addBlockIdentifier(NoteBlocks.addingIdentifier("abc123", to: block, in: otherNote.text), to: otherNote.path,
                                               expectingText: otherNote.text)
        XCTAssertEqual((otherNote.text as NSString).substring(with: otherNote.selection), "being")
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

    /// The words typed while the base wrote the file stood against Graphite's own version, and the note asked which to keep.
    func testWordsTypedWhileABaseWritesTheNoteStayWithItsChange() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Dune.md": "---\nrating: 4\n---\nText\n"])
        try await testBed.open("Dune.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        let saveOpenNote = try XCTUnwrap(workspace.baseNoteServices?.saveOpenNote)
        var takingInChange: Task<Void, Never>?
        let model = BaseDocumentModel(source: .inline("views:\n  - type: table\n    name: Table\n"), contextPath: try VaultPath("Books.base"),
                                      store: try XCTUnwrap(workspace.store), index: try XCTUnwrap(workspace.index),
                                      didSaveFile: { path in takingInChange = workspace.filesSavedOutsideEditors([path]) })
        model.saveOpenNote = { path in
            await saveOpenNote(path)
            note.text += "Typed meanwhile.\n"
        }

        let isSet = await model.setProperty(.note("rating"), of: note.path, to: .number(5))
        XCTAssertTrue(isSet, model.actionErrorMessage ?? "")
        await takingInChange?.value

        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertEqual(note.text, "---\nrating: 5\n---\nText\nTyped meanwhile.\n")
        try await assertTypingGoesOnWithoutConflict(in: note, vault: vault)
    }

    /// The base told the window of a note at the old place, where no tab was any more.
    func testANoteABaseWroteJustBeforeItsFileMovedShowsTheChange() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Dune.md": "---\nrating: 4\n---\nText\n"])
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        try await testBed.open("Dune.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession), store = try XCTUnwrap(workspace.store)
        let oldPath = note.path
        let snapshot = try await store.read(oldPath, maximumBytes: MarkdownSession.maximumEditableBytes)
        _ = try await store.save(Data("---\nrating: 5\n---\nText\n".utf8), at: oldPath, expecting: .revision(snapshot.revision))

        await workspace.rename(oldPath, to: "Dune Messiah")
        await workspace.filesSavedOutsideEditors([oldPath]).value

        XCTAssertEqual(note.path.rawValue, "Dune Messiah.md")
        XCTAssertEqual(note.text, "---\nrating: 5\n---\nText\n")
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
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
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

    /// A tab that had read the note just before the rename wrote it went on with the old name, and its next save was a question.
    func testANoteBeingOpenedAsItsPropertyIsRenamedShowsTheNewName() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["First.md": "---\nrating: 1\n---\nText\n"])
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        let store = try XCTUnwrap(workspace.store), path = try VaultPath("First.md")
        let snapshotOfTheTab = try await store.read(path, maximumBytes: MarkdownSession.maximumEditableBytes)
        let readStarted = expectation(description: "The rename is reading the note")
        readStarted.assertForOverFulfill = false
        let presenter = PausingNotePresenter(location: vault.appendingPathComponent("First.md"), readStarted: readStarted)
        NSFileCoordinator.addFilePresenter(presenter)
        defer { presenter.resumeRead(); NSFileCoordinator.removeFilePresenter(presenter) }

        let renaming = Task { await workspace.renameProperty("rating", to: "score") }
        await fulfillment(of: [readStarted], timeout: 5)
        // The session a tab makes as it opens the note, from the file read before the rename.
        let note = try MarkdownSession(path: path, snapshot: snapshotOfTheTab, store: store, openNotes: workspace.processServices.openNotes) { _ in }
        for _ in 0..<8 { presenter.resumeRead() } // It is read again once it is written, and as it is saved.
        await renaming.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(note.text, "---\nscore: 1\n---\nText\n")
        try await assertTypingGoesOnWithoutConflict(in: note, vault: vault)
    }

    /// The property was renamed in every note without its choices, so a Status lost its groups, colours and order.
    func testAPropertyRenamedInEveryNoteKeepsItsChoices() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Task.md": "---\nstatus: Open\n---\nText\n"])
        let store = try XCTUnwrap(workspace.store)
        let statusChoices = PropertyChoiceSet.starting(style: .status, withValues: ["Open"])
        try await store.updatePropertyChoices { written in written.setChoices(statusChoices, forKey: "status") }
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }

        await workspace.renameProperty("status", to: "stage")

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try testBed.text(of: "Task.md", in: vault), "---\nstage: Open\n---\nText\n")
        let writtenChoices = try await store.propertyChoices()
        XCTAssertEqual(writtenChoices.choices(forKey: "stage"), statusChoices)
        XCTAssertEqual(workspace.propertyChoiceAccess?.choices("stage"), statusChoices, "The note's panel offers them at once.")
    }

    /// The file of types cannot be read, as one another program left half written. The notes were renamed, but search and the
    /// sidebar went on with the old name, and the choices were left behind too.
    func testAPropertyRenamedBesideADamagedTypesFileIsFoundByItsNewNameAndKeepsItsChoices() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Task.md": "---\nstatus: Open\n---\nText\n", ".obsidian/types.json": "{\"types\":"])
        let store = try XCTUnwrap(workspace.store), index = try XCTUnwrap(workspace.index)
        let statusChoices = PropertyChoiceSet.starting(style: .status, withValues: ["Open"])
        try await store.updatePropertyChoices { written in written.setChoices(statusChoices, forKey: "status") }
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }

        await workspace.renameProperty("status", to: "stage")

        XCTAssertTrue(workspace.errorMessage?.contains("types.json") == true)
        XCTAssertEqual(try testBed.text(of: ".obsidian/types.json", in: vault), "{\"types\":")
        let writtenChoices = try await store.propertyChoices()
        XCTAssertEqual(writtenChoices.choices(forKey: "stage"), statusChoices)
        try await waitUntil("the new name in the index") { try await index.paths(withPropertyKey: "stage") == [try VaultPath("Task.md")] }
    }

    /// A property typed a moment before was not in the index yet, so its note kept the old name without a word.
    func testAPropertyJustTypedIsRenamedToo() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Book.md": "Text\n", "Other.md": "---\nrating: 2\n---\n"])
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        try await testBed.open("Book.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "---\nrating: 1\n---\nText\n"

        await workspace.renameProperty("rating", to: "score")

        XCTAssertNil(workspace.errorMessage)
        try await note.save()
        XCTAssertEqual(try testBed.text(of: "Book.md", in: vault), "---\nscore: 1\n---\nText\n")
        XCTAssertEqual(try testBed.text(of: "Other.md", in: vault), "---\nscore: 2\n---\n")
    }

    /// The notes are read and written in groups: an open one goes through its editor, and one that has the new name too stays as it is.
    func testAPropertyIsRenamedInEveryNoteOfSeveralGroups() async throws {
        var files = ["Both.md": "---\nrating: 1\nscore: 2\n---\n", "Open.md": "---\nrating: 3\n---\nText\n", "Marked.md": "\u{FEFF}---\nrating: 4\n---\n"]
        for number in 0..<70 { files["Book \(number).md"] = "---\nrating: \(number)\n---\nBook\n" }
        let (workspace, vault) = try await testBed.openedWorkspace(files: files)
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        try await testBed.open("Open.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text += "Typed.\n"

        await workspace.renameProperty("rating", to: "score")

        for number in 0..<70 { XCTAssertEqual(try testBed.text(of: "Book \(number).md", in: vault), "---\nscore: \(number)\n---\nBook\n") }
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Marked.md")), Data("\u{FEFF}---\nscore: 4\n---\n".utf8))
        XCTAssertEqual(try testBed.text(of: "Both.md", in: vault), files["Both.md"])
        XCTAssertTrue(workspace.errorMessage?.contains("was renamed in 72 notes, but not in 1 note") == true, workspace.errorMessage ?? "Nothing was said.")
        try await note.save()
        XCTAssertEqual(try testBed.text(of: "Open.md", in: vault), "---\nscore: 3\n---\nText\nTyped.\n")
    }

    /// A sync brings a new version of one note after the rename read it and before it is written: that note keeps what came,
    /// is named, and the others are renamed.
    func testANoteChangedElsewhereWhileItsPropertyIsRenamedKeepsWhatCame() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "First.md": "---\nrating: 1\n---\n", "Second.md": "---\nrating: 2\n---\n", "Third.md": "---\nrating: 3\n---\n"
        ])
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        let textThatCame = "---\nrating: 5\n---\nFrom the iPad\n"
        let sync = WritingBeforeWritersPresenter(location: vault.appendingPathComponent("Second.md"), text: textThatCame)
        NSFileCoordinator.addFilePresenter(sync)
        defer { NSFileCoordinator.removeFilePresenter(sync) }

        await workspace.renameProperty("rating", to: "score")

        XCTAssertEqual(try testBed.text(of: "First.md", in: vault), "---\nscore: 1\n---\n")
        XCTAssertEqual(try testBed.text(of: "Second.md", in: vault), textThatCame)
        XCTAssertEqual(try testBed.text(of: "Third.md", in: vault), "---\nscore: 3\n---\n")
        XCTAssertTrue(workspace.errorMessage?.contains("was renamed in 2 notes, but not in 1 note:\n“Second”") == true, workspace.errorMessage ?? "Nothing was said.")
    }

    /// Only the notes read so far would be renamed, and the rest would keep the old name without a word.
    func testAPropertyIsNotRenamedBeforeTheVaultWasRead() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Book.md": "---\nrating: 1\n---\n"])
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        workspace.indexScan.hasFinished = false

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

    /// Add Property in another note started the property in its old type until some note had been saved.
    func testATypeGivenInTheSidebarIsTheOneAddPropertyUses() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Agent.md": "---\ncode: 7\n---\nText\n"])
        try await waitUntil { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let typeBefore = await workspace.propertySuggestions.vaultNames().first?.type

        await workspace.setPropertyType(.text, forKey: "code")

        let typeAfter = await workspace.propertySuggestions.vaultNames().first?.type
        XCTAssertEqual([typeBefore, typeAfter], [.number, .text])
    }

    // MARK: Links that write into a note

    func testALinkWithPrependPutsItsTextAtTheStartOfTheNoteOfThatName() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Journal/Log.md": "---\nstatus: open\n---\nFirst"])
        try await waitUntil { workspace.indexScan.hasFinished }
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?name=Log&content=Second&prepend=true&silent=true")))
        XCTAssertNil(workspace.errorMessage)
        let text = try String(contentsOf: vault.appendingPathComponent("Journal/Log.md"), encoding: .utf8)
        XCTAssertEqual(text, "---\nstatus: open\n---\nSecond\n\nFirst")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Log.md").path), "No second note.")
    }

    #if os(macOS)
    /// The link's text replaced the whole note's with the cursor at its end, where the person's next words went.
    func testALinkThatAddsTextToTheNoteBeingTypedInLeavesTheCursorWhereItIs() async throws {
        let text = "# Tasks\n- one\n\n# Ideas\nFirst here.\n\nLast.\n"
        for (options, expected) in [("append=true", "# Tasks\n- one\n\n# Ideas\nFirst typed more here.\n\nLast.\nAdded"),
                                    ("append=true&heading=Tasks", "# Tasks\n- one\nAdded\n\n# Ideas\nFirst typed more here.\n\nLast.\n")] {
            let (workspace, _) = try await testBed.openedWorkspace(files: ["Log.md": text])
            try await testBed.open("Log.md", in: workspace)
            let note = try XCTUnwrap(workspace.markdownSession)
            let fixture = try MacMarkdownEditorFixture(showing: note)
            defer { fixture.tearDown() }
            note.isEditorAttached = true
            fixture.textView.setSelectedRange(NSRange(location: (text as NSString).range(of: "here").location, length: 0))
            fixture.textView.insertText("typed ", replacementRange: fixture.textView.selectedRange())
            // A command the editor has not made yet must not make it lose the link's text.
            note.request(EditorInsertion(text: "more ", range: note.selection))
            await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&content=Added&silent=true&" + options)))
            _ = fixture.coordinator.applyPendingInsertions(to: fixture.textView)
            XCTAssertNil(workspace.errorMessage)
            XCTAssertEqual(fixture.textView.string, expected)
            XCTAssertEqual(fixture.textView.selectedRange(), NSRange(location: (expected as NSString).range(of: "here").location, length: 0))
        }
    }

    /// The note has a Japanese word, or an accent, only once it is finished: a link's text landed that many letters
    /// before its place ("LastAdded."), and in another window the word asked about two versions.
    func testALinkThatComesWhileAWordIsComposedAddsItsTextWhereItBelongs() async throws {
        let text = "# Tasks\n- one\n\n# Ideas\nFirst here.\n\nLast.\n"
        for isInAnotherWindow in [false, true] {
            let vault = try testBed.makeVault(files: ["Log.md": text])
            let services = try testBed.isolatedDevice().makeServices()
            let workspace = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
            let window = isInAnotherWindow ? WorkspaceModel(processServices: services, clock: LiveApplicationClock()) : workspace
            try await workspace.openFolderAsVault(vault)
            if isInAnotherWindow { try await window.openFolderAsVault(vault) }
            try await testBed.open("Log.md", in: window)
            let note = try XCTUnwrap(window.markdownSession)
            let fixture = try MacMarkdownEditorFixture(showing: note)
            defer { fixture.tearDown() }
            note.isEditorAttached = true
            let selectedText = NSRange(location: NSNotFound, length: 0)
            fixture.textView.setSelectedRange(NSRange(location: (text as NSString).range(of: "here").location, length: 0))
            fixture.textView.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: selectedText)

            await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&content=Added&silent=true&append=true")))
            _ = fixture.coordinator.applyPendingInsertions(to: fixture.textView)
            fixture.textView.insertText("ん ", replacementRange: selectedText)
            try await note.save()

            XCTAssertNil(workspace.errorMessage)
            XCTAssertEqual(fixture.textView.string, "# Tasks\n- one\n\n# Ideas\nFirst にほん here.\n\nLast.\nAdded")
            XCTAssertEqual(try testBed.text(of: "Log.md", in: vault), fixture.textView.string)
        }
    }

    /// A line captured, a reminder ticked, or a plugin's change comes by itself too, made for the text without the word.
    func testAnEditFromElsewhereGoesPastTheWordBeingComposed() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Log.md": "Words here.\n- [ ] Call\n"])
        try await testBed.open("Log.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        let fixture = try MacMarkdownEditorFixture(showing: note)
        defer { fixture.tearDown() }
        note.isEditorAttached = true
        fixture.textView.setSelectedRange(NSRange(location: 6, length: 4))
        fixture.textView.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))

        let box = (note.text as NSString).range(of: "[ ]")
        note.apply(MarkdownTextEdit(range: box, replacement: "[x]", selectionAfter: note.selection))
        note.addCapturedLine("- Milk")
        _ = fixture.coordinator.applyPendingInsertions(to: fixture.textView)

        XCTAssertEqual(fixture.textView.string, "Words にほ.\n- [x] Call\n- Milk\n")
        XCTAssertEqual(fixture.textView.selectedRange(), NSRange(location: 8, length: 0))
    }
    #endif

    /// The other window learned of the link's text a moment later, and a word typed until then asked about two versions.
    func testTheNextWordInAnotherWindowIsTypedInTheTextWithTheLinksWords() async throws {
        let vault = try testBed.makeVault(files: ["Log.md": "First\n"])
        let services = try testBed.isolatedDevice().makeServices()
        let workspace = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        let otherWindow = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault)
        try await otherWindow.openFolderAsVault(vault)
        try await testBed.open("Log.md", in: otherWindow)
        let note = try XCTUnwrap(otherWindow.markdownSession)

        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=Log&content=Added&silent=true&append=true")))

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(note.text, "First\nAdded")
        try await assertTypingGoesOnWithoutConflict(in: note, vault: vault)
    }

    /// Graphite in the background, with the note open, hears nothing of another device: the line was added to the old text,
    /// and the note asked about two versions.
    func testALineAddedAfterAnotherDeviceChangedTheOpenNoteGoesUnderItsText() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["2026-11-01.md": "# Day\n"])
        workspace.setCorePluginEnabled(.dailyNotes, true)
        try await testBed.open("2026-11-01.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession), date = try noon(of: 1)
        let fileOfNote = vault.appendingPathComponent("2026-11-01.md")
        func writeOnAnotherDevice(_ line: String) throws { try (note.text + line + "\n").write(to: fileOfNote, atomically: true, encoding: .utf8) }

        try writeOnAnotherDevice("From the iPad")
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://new?file=2026-11-01&content=Linked%0A&silent=true&append=true")))
        XCTAssertEqual(note.text, "# Day\nFrom the iPad\nLinked\n")
        try writeOnAnotherDevice("From the iPad again")
        let isCaptured = await workspace.captureIntoTodaysNote("Captured", on: date)
        XCTAssertTrue(isCaptured)
        try writeOnAnotherDevice("From the iPad at last")
        let outcome = try await addByShortcut("Called", to: vault, openNotes: workspace.processServices.openNotes, date: date)

        XCTAssertTrue(outcome.isSaved)
        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertNil(workspace.errorMessage)
        let endings = note.text.split(separator: "\n").map { line in line.split(separator: " ").last.map(String.init) ?? "" }
        XCTAssertEqual(endings, ["Day", "iPad", "Linked", "again", "Captured", "last", "Called"], note.text)
        XCTAssertEqual(try testBed.text(of: "2026-11-01.md", in: vault), note.text)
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
        try await waitUntil { workspace.indexScan.hasFinished }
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

        try await waitUntil { workspace.indexScan.hasFinished }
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

    /// The copies move with a renamed note, and a list of them shown before still names the old places: the person was told of
    /// a file "1798058545248.md" that couldn't be opened.
    func testRestoringAVersionListedBeforeTheNoteWasRenamedSaysWhereTheVersionsAre() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Log.md": "Now."])
        let path = try VaultPath("Log.md"), fileRecovery = try XCTUnwrap(workspace.fileRecovery)
        try fileRecovery.takeSnapshot(of: "Earlier.", for: path, minimumInterval: 0)
        let snapshot = try XCTUnwrap(try fileRecovery.snapshots(for: path).first)
        try await waitUntil { workspace.indexScan.hasFinished }
        await workspace.rename(path, to: "Diary")
        await workspace.latestRecoveryWork?.value

        await workspace.restore(snapshot, of: path)

        XCTAssertEqual(workspace.errorMessage, FileRecoveryRestoreError.versionNoLongerKept(noteName: "Log.md").errorDescription)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Log.md").path))
        XCTAssertEqual(try testBed.text(of: "Diary.md", in: vault), "Now.")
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

/// Another program that writes the file just before whoever asked to write it.
private final class WritingBeforeWritersPresenter: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let text: String

    init(location: URL, text: String) {
        presentedItemURL = location.resolvingSymlinksInPath()
        self.text = text
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
    }

    func relinquishPresentedItem(toWriter writer: @escaping @Sendable ((@Sendable () -> Void)?) -> Void) {
        if let presentedItemURL { try? Data(text.utf8).write(to: presentedItemURL) }
        writer(nil)
    }
}
