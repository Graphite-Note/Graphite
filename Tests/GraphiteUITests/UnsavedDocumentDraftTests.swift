/**
 * File: UnsavedDocumentDraftTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Text that cannot reach its file outlives the app in a draft outside the vault, against
 *              real temporary folders: restored on reopen, cleared by a save, never written over a
 *              newer file, and quitting is not refused for good.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class UnsavedDocumentDraftTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    // MARK: A note that cannot be saved

    /// The hunt's case: a conflict while typing, then the app ends. The later launch shows
    /// the text with the conflict still open, and the newer file is not touched.
    func testConflictedTextComesBackAfterTheAppEndsAndNeverOverwritesTheNewerFile() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed on the iPad"
        try Data("from another device".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        XCTAssertTrue(note.hasExternalConflict)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let draftsBeforeEnding = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(draftsBeforeEnding.map(\.contents), [Data("typed on the iPad".utf8)], "The conflict alone keeps the text.")

        let (laterLaunch, laterNote) = try await laterLaunchWindow(showing: "Lecture.md", vaultIdentifier: vaultIdentifier)
        XCTAssertEqual(laterNote.text, "typed on the iPad")
        XCTAssertTrue(laterNote.hasExternalConflict, "The file is newer than the text, so this is the same conflict.")
        XCTAssertNotNil(laterLaunch.errorMessage)
        do {
            try await laterNote.save()
            XCTFail("A newer file is never overwritten.")
        } catch { XCTAssertEqual(error as? GraphiteError, .conflict) }
        await laterNote.checkExternalChange()
        XCTAssertTrue(laterNote.hasExternalConflict, "Checking the file again does not end the conflict.")
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "from another device")
    }

    /// Saving failed for another reason (here the folder is read-only) and the file is
    /// still the version the text was made over: the text goes on to be saved.
    func testTextOfAFailedSaveComesBackAndIsSavedWhenTheFileIsStillTheSameVersion() async throws {
        let vault = try makeVault(["Folder/Lecture.md": "saved"])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let (window, note) = try await window(showing: "Folder/Lecture.md", in: vault)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        note.text = "typed"
        do { try await note.save(); XCTFail("A read-only folder takes no save.") } catch {}
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)

        let (_, laterNote) = try await laterLaunchWindow(showing: "Folder/Lecture.md", vaultIdentifier: vaultIdentifier)
        XCTAssertEqual(laterNote.text, "typed")
        XCTAssertFalse(laterNote.hasExternalConflict)
        try await laterNote.save()
        XCTAssertEqual(try text(of: "Folder/Lecture.md", in: vault), "typed")
        let draftsAfterSaving = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(draftsAfterSaving, [], "A successful save clears the draft.")
    }

    /// A vault whose text could not be saved, as one whose folder is gone, is not taken off the list without a word: the
    /// text goes with it.
    func testRemovingAVaultAsksFirstWhenItKeepsUnsavedText() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let knownVault = try XCTUnwrap(window.vaultLibrary.vault(withIdentifier: vaultIdentifier))
        let lossWithoutDrafts = await window.unsavedTextLostByRemoving(knownVault)
        XCTAssertNil(lossWithoutDrafts, "Nothing to lose, nothing asked.")

        note.text = "typed"
        let isSafe = await window.keepUnsavedTextInDrafts()
        XCTAssertTrue(isSafe)
        let loss = await window.unsavedTextLostByRemoving(knownVault)
        XCTAssertEqual(loss?.vault, knownVault)
        XCTAssertEqual(loss?.message.contains("“Lecture.md”"), true, loss?.message ?? "")

        // First without the note, as an autosave that finds "typed" in the file rightly forgets the draft.
        let noteLocation = vault.appendingPathComponent("Lecture.md")
        try FileManager.default.removeItem(at: noteLocation)
        let lossWithoutTheFile = await window.unsavedTextLostByRemoving(knownVault)
        XCTAssertNotNil(lossWithoutTheFile, "A file that cannot be read holds no text.")
        try Data("typed".utf8).write(to: noteLocation)
        let lossOnceInTheFile = await window.unsavedTextLostByRemoving(knownVault)
        XCTAssertNil(lossOnceInTheFile, "The file has the text, so the draft holds nothing that would go with it.")
    }

    func testChoosingTheOtherVersionClearsTheDraft() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed"
        try Data("other".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        try await note.reload()
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
    }

    func testSaveACopyEndsTheConflictAndClearsTheDraft() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed"
        try Data("other".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        _ = try await note.saveSeparateCopy()
        XCTAssertEqual(note.text, "other")
        XCTAssertEqual(try text(of: "Lecture Graphite edits.md", in: vault), "typed")
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
    }

    /// Saves that succeed never touch the drafts folder: no draft, not even the folder.
    func testNormalSavesWriteNoDraft() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (_, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed"
        try await note.save()
        XCTAssertFalse(FileManager.default.fileExists(atPath: processServices.unsavedDrafts.directory.path))
    }

    /// Leaving the screen writes the draft before the save, which may be slow; the save
    /// that then succeeds clears it. A note undone back to the file needs no draft either.
    func testADraftKeptBeforeASuccessfulSaveIsClearedByIt() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        note.text = "typed"
        let isSafe = await window.keepUnsavedTextInDrafts()
        XCTAssertTrue(isSafe)
        let keptDrafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(keptDrafts.count, 1)
        try await note.save()
        let draftsAfterSave = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(draftsAfterSave, [])

        note.text = "typed more"
        _ = await window.keepUnsavedTextInDrafts()
        note.text = "typed"
        try await note.save()
        let draftsAfterUndo = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(draftsAfterUndo, [])
    }

    /// HUNT-928: leaving the screen keeps the draft before the save, which is what takes a property's field in.
    func testAPropertysValueBeingTypedIsInTheDraftKeptBeforeTheSave() async throws {
        let vault = try makeVault(["Lecture.md": "---\ncourse: EE\n---\n"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let typedText = "---\ncourse: EE-202\n---\n"
        note.blockViews.setOpenFieldCommit({ note.text = typedText }, ofProperty: "course")
        let isSafe = await window.keepUnsavedTextInDrafts()
        XCTAssertTrue(isSafe)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data(typedText.utf8)])
        note.blockViews.setOpenFieldCommit(nil, ofProperty: "course")
    }

    /// HUNT-928: a table's cell writes its text only once typing pauses, or as the note is saved.
    func testATableCellBeingTypedIsInTheDraftKeptBeforeTheSave() async throws {
        let vault = try makeVault(["Lecture.md": "| Course |\n| --- |\n| EE |\n"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let typedText = "| Course |\n| --- |\n| EE-202 |\n"
        note.blockViews.draftCommits[ObjectIdentifier(self)] = { note.text = typedText }
        let isSafe = await window.keepUnsavedTextInDrafts()
        XCTAssertTrue(isSafe)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data(typedText.utf8)])
        note.blockViews.draftCommits = [:]
    }

    /// Save as Template takes the note as it reads on screen, with the cell and the property being typed.
    func testSaveAsTemplateTakesWhatIsBeingTypedInATableCell() async throws {
        let vault = try makeVault(["Lecture.md": "| Course |\n| --- |\n| EE |\n"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let typedText = "| Course |\n| --- |\n| EE-202 |\n"
        note.blockViews.draftCommits[ObjectIdentifier(self)] = { note.text = typedText }
        window.startSavingNoteAsTemplate()
        XCTAssertEqual(window.noteTemplateSaveRequest?.text, typedText)
        note.blockViews.draftCommits = [:]
    }

    /// Another device's version arrives before a table's cell wrote its last keys: they count as text not saved, and the
    /// person chooses. The note took the other version, and the cell its words, without them.
    func testAnotherDevicesVersionDoesNotTakeTheKeysJustTypedInATableCell() async throws {
        let vault = try makeVault(["Lecture.md": "| Course |\n| --- |\n| EE |\n"])
        let (_, note) = try await window(showing: "Lecture.md", in: vault)
        let typedText = "| Course |\n| --- |\n| EE-202 |\n"
        note.blockViews.draftCommits[ObjectIdentifier(self)] = { note.text = typedText }
        try Data("| Course |\n| --- |\n| CS |\n".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        XCTAssertEqual(note.text, typedText)
        XCTAssertTrue(note.hasExternalConflict)
        note.blockViews.draftCommits = [:]
    }

    /// Leaving the window while an autosave runs: the save ends first, and the draft written after it goes too. Left
    /// there, it came back as text that could not be saved once another device had changed the note.
    func testADraftWrittenWhileTheSaveEndsIsCleared() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let unsavedDrafts = processServices.unsavedDrafts
        note.text = "typed"
        // Held ahead of the note's draft in the queue, so that the draft is written only once the save has ended.
        let saveHasEnded = DispatchSemaphore(value: 0)
        let hold = unsavedDrafts.enqueue { saveHasEnded.wait(timeout: .now() + 30) == .success }
        // Runs at once, up to the wait for the queue: the note has its text unsaved then, so there is a draft to write.
        let keepingNote = Task.immediate { @MainActor in await note.keepUnsavedTextInDraft() }
        do { try await note.save() } catch { XCTFail("The save failed: \(error)") }
        XCTAssertFalse(note.hasUnsavedChanges)
        saveHasEnded.signal()
        let wasHeldUntilTheSaveEnded = await hold.value
        XCTAssertTrue(wasHeldUntilTheSaveEnded)
        let isSafe = await keepingNote.value
        XCTAssertTrue(isSafe)
        let drafts = await unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
    }

    /// A draft whose text is what the file holds has nothing to bring back and goes.
    func testADraftEqualToTheFileIsRemovedOnReopen() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        note.text = "typed"
        _ = await window.keepUnsavedTextInDrafts()
        try Data("typed".utf8).write(to: vault.appendingPathComponent("Lecture.md"))

        let (laterLaunch, laterNote) = try await laterLaunchWindow(showing: "Lecture.md", vaultIdentifier: vaultIdentifier)
        XCTAssertEqual(laterNote.text, "typed")
        XCTAssertFalse(laterNote.hasUnsavedChanges)
        XCTAssertNil(laterLaunch.errorMessage)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
    }

    /// The byte-order mark stays what the file has, whichever version wins.
    func testRestoredTextKeepsTheFilesByteOrderMarkWhenSaved() async throws {
        let vault = try makeVault([:])
        let bytes = Data([0xEF, 0xBB, 0xBF]) + Data("saved".utf8)
        try bytes.write(to: vault.appendingPathComponent("Lecture.md"))
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        note.text = "typed"
        _ = await window.keepUnsavedTextInDrafts()

        let (_, laterNote) = try await laterLaunchWindow(showing: "Lecture.md", vaultIdentifier: vaultIdentifier)
        try await laterNote.save()
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Lecture.md")), Data([0xEF, 0xBB, 0xBF]) + Data("typed".utf8))
    }

    // MARK: A canvas

    func testCanvasEditsInConflictComeBackAfterTheAppEnds() async throws {
        let original = #"{"nodes":[],"edges":[]}"#
        let vault = try makeVault(["Board.canvas": original])
        let window = try await openWindow(on: vault)
        await window.open(try VaultPath("Board.canvas"))
        let canvas = try XCTUnwrap(window.tabDocuments.values.compactMap(\.canvasSession).first)
        canvas.isWriting = true
        XCTAssertNotNil(canvas.addTextCard())
        let other = #"{"nodes":[],"edges":[]} "#
        try Data(other.utf8).write(to: vault.appendingPathComponent("Board.canvas"))
        await canvas.checkExternalChange()
        XCTAssertTrue(canvas.hasExternalConflict)
        let editedBytes = canvas.file.data
        try? await canvas.save()
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)

        processServices = device.makeServices()
        let laterLaunch = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await laterLaunch.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)
        await laterLaunch.open(try VaultPath("Board.canvas"))
        let laterCanvas = try XCTUnwrap(laterLaunch.tabDocuments.values.compactMap(\.canvasSession).first)
        XCTAssertEqual(laterCanvas.file.data, editedBytes)
        XCTAssertTrue(laterCanvas.hasExternalConflict)
        XCTAssertEqual(try text(of: "Board.canvas", in: vault), other, "The newer file is not touched.")
    }

    /// A canvas in two windows is one board: the second shows the edits the first could not save, with the same question.
    func testACanvasOpenedInASecondWindowShowsTheFirstOnesEditsAndTheirQuestion() async throws {
        let vault = try makeVault(["Board.canvas": #"{"nodes":[],"edges":[]}"#])
        let (window, canvas) = try await windowWithACanvasInConflict(in: vault)
        let (secondWindow, secondCanvas) = try await windowWithACanvas(in: vault)
        XCTAssertTrue(secondCanvas.hasExternalConflict)
        XCTAssertEqual(secondCanvas.file.data, canvas.file.data)
        XCTAssertNil(secondWindow.errorMessage)

        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [canvas.file.data])
        XCTAssertTrue(canvas.hasExternalConflict)
    }

    /// Two windows with edits of one canvas and a file another app changed: there is one draft for the canvas, and it held
    /// only the edits of the window that wrote it last (HUNT-2016).
    func testTheEditsOfBothWindowsAreKeptAtQuitWhenTheFileChanged() async throws {
        let vault = try makeVault(["Board.canvas": #"{"nodes":[],"edges":[]}"#])
        let (window, canvas) = try await windowWithACanvas(in: vault), (secondWindow, secondCanvas) = try await windowWithACanvas(in: vault)
        let card = try XCTUnwrap(canvas.addTextCard())
        canvas.updateTextEdit("Typed in the first window")
        let group = try XCTUnwrap(secondCanvas.addGroup())
        try writeAnotherVersion(ofCanvasIn: vault)
        await canvas.checkExternalChange()
        try await waitUntil("the first window asks about the two versions") { canvas.hasExternalConflict }
        await secondCanvas.checkExternalChange()
        try await waitUntil("the second window asks about the two versions") { secondCanvas.hasExternalConflict }

        for windowQuitting in [window, secondWindow] {
            let isSafe = await windowQuitting.keepUnsavedTextInDrafts()
            XCTAssertTrue(isSafe)
        }

        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.count, 1)
        let keptCanvas = try CanvasFile(data: try XCTUnwrap(drafts.first).contents)
        XCTAssertEqual(keptCanvas.node(withIdentifier: card)?.content, .text("Typed in the first window"))
        XCTAssertNotNil(keptCanvas.node(withIdentifier: group))
    }

    /// The question is about one board: the file's version chosen in one window is what both show, and no draft brings the
    /// edits back that were given up.
    func testAnAnswerInOneWindowIsTheAnswerOfBoth() async throws {
        let vault = try makeVault(["Board.canvas": #"{"nodes":[],"edges":[]}"#])
        let (window, canvas) = try await windowWithACanvas(in: vault), (secondWindow, secondCanvas) = try await windowWithACanvas(in: vault)
        XCTAssertNotNil(canvas.addTextCard())
        XCTAssertNotNil(secondCanvas.addGroup())
        // At once, with no wait after the edits: neither canvas has saved its own by then.
        try writeAnotherVersion(ofCanvasIn: vault)
        // On a slow Mac a canvas is saving itself by the time it looks: it then asks once that save has ended.
        await canvas.checkExternalChange()
        try await waitUntil("the first window asks about the two versions") { canvas.hasExternalConflict }
        await secondCanvas.checkExternalChange()
        try await waitUntil("the second window asks about the two versions") { secondCanvas.hasExternalConflict }
        try await secondCanvas.reload()

        XCTAssertFalse(canvas.hasExternalConflict)
        XCTAssertNil(canvas.errorMessage)
        XCTAssertEqual(canvas.file.data, try Data(contentsOf: vault.appendingPathComponent("Board.canvas")))
        XCTAssertEqual(canvas.file.data, secondCanvas.file.data)
        let isSafe = await window.keepUnsavedTextInDrafts()
        XCTAssertTrue(isSafe)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [])
        withExtendedLifetime(secondWindow) {} // Open until here, as the person has it.
    }

    /// A window with a card added to Board.canvas, which another app changed before the card was saved.
    private func windowWithACanvasInConflict(in vault: URL) async throws -> (WorkspaceModel, CanvasSession) {
        let (window, canvas) = try await windowWithACanvas(in: vault)
        XCTAssertNotNil(canvas.addTextCard())
        try writeAnotherVersion(ofCanvasIn: vault)
        // On a slow Mac the canvas is saving itself by the time it looks: it then asks once that save has ended.
        await canvas.checkExternalChange()
        try await waitUntil("the window asks about the two versions") { canvas.hasExternalConflict }
        return (window, canvas)
    }

    private func windowWithACanvas(in vault: URL) async throws -> (WorkspaceModel, CanvasSession) {
        let window = try await openWindow(on: vault)
        await window.open(try VaultPath("Board.canvas"))
        let canvas = try XCTUnwrap(window.tabDocuments.values.compactMap(\.canvasSession).first)
        canvas.isWriting = true
        return (window, canvas)
    }

    private func writeAnotherVersion(ofCanvasIn vault: URL) throws {
        try Data(#"{"nodes":[],"edges":[]} "#.utf8).write(to: vault.appendingPathComponent("Board.canvas"))
    }

    /// A save that failed left a draft; the edit was then undone, so there is nothing for the draft to bring back.
    func testUndoingWhatCouldNotBeSavedClearsTheCanvasDraft() async throws {
        let original = #"{"nodes":[],"edges":[]}"#
        let vault = try makeVault(["Folder/Board.canvas": original])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let window = try await openWindow(on: vault)
        await window.open(try VaultPath("Folder/Board.canvas"))
        let canvas = try XCTUnwrap(window.tabDocuments.values.compactMap(\.canvasSession).first)
        canvas.isWriting = true
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        XCTAssertNotNil(canvas.addGroup())
        do { try await canvas.save(); XCTFail("A read-only folder takes no save.") } catch {}
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let draftsAfterFailure = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(draftsAfterFailure.count, 1)
        XCTAssertNotNil(canvas.errorMessage)

        canvas.undoAvailability.undo()
        XCTAssertEqual(canvas.file.data, Data(original.utf8))
        try await canvas.save()
        XCTAssertNil(canvas.errorMessage, "Nothing is left that could not be saved.")
        let draftsAfterUndo = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(draftsAfterUndo.map(\.contents), [], "The group would come back the next time the canvas opens.")
    }

    // MARK: Files that moved or went

    /// Undone, and the tab closed or another note opened in it before the next autosave.
    func testUndoingWhatCouldNotBeSavedAndLeavingTheNoteClearsTheDraft() async throws {
        let vault = try makeVault(["Lecture.md": "saved", "Other.md": "other"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        note.text = "typed"
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Lecture.md"))
        try? await note.save() // Refused: the file is gone.
        let keptDrafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(keptDrafts.map(\.contents), [Data("typed".utf8)])

        note.text = "saved"
        window.removeTabDocuments([window.layout.activeTab.id])

        let draftsAfterLeaving = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertTrue(draftsAfterLeaving.isEmpty, "It came back at the next start as text that could not be saved.")
    }

    /// Once what could not be saved is undone no save follows, and only a save took the message away.
    func testUndoingWhatCouldNotBeSavedTakesTheNotesMessageAway() async throws {
        let vault = try makeVault(["Folder/Lecture.md": "saved"])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // Clean-up of a folder that goes anyway.
        let (_, note) = try await window(showing: "Folder/Lecture.md", in: vault)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        note.text = "typed"
        do { try await note.save(); XCTFail("A read-only folder takes no save.") } catch {}
        XCTAssertNotNil(note.errorMessage)

        note.text = "saved"
        try await note.save()
        XCTAssertNil(note.errorMessage)

        note.errorMessage = "The link could not be followed."
        try await note.save()
        XCTAssertNotNil(note.errorMessage, "A message about something else stays.")
    }

    /// The note is gone when the app comes back: the draft becomes a copy where it was, with
    /// its folder made again, and the person is told.
    func testADraftOfAGoneNoteBecomesACopyInItsFolder() async throws {
        let vault = try makeVault(["Course/Lecture.md": "saved", "Other.md": ""])
        let (window, note) = try await window(showing: "Course/Lecture.md", in: vault)
        note.text = "typed"
        _ = await window.keepUnsavedTextInDrafts()
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Course"))
        processServices = device.makeServices() // A new process has told nobody yet.

        let laterLaunch = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await laterLaunch.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)
        XCTAssertEqual(try text(of: "Course/Lecture Graphite edits.md", in: vault), "typed")
        XCTAssertEqual(laterLaunch.unsavedTextOffer?.paths, [try VaultPath("Course/Lecture Graphite edits.md")])
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
    }

    /// A note with a draft but no open tab is named when the vault opens.
    func testADraftOfANoteWithoutATabIsNamedWhenTheVaultOpens() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed"
        _ = await window.keepUnsavedTextInDrafts()
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        processServices = device.makeServices()

        let laterLaunch = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await laterLaunch.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)
        XCTAssertTrue(laterLaunch.unsavedTextOffer?.message.contains("“Lecture.md”") == true)
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "saved")
    }

    func testADraftFollowsItsNoteWhenItIsRenamed() async throws {
        let vault = try makeVault(["Lecture.md": "saved", "Other.md": ""])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed"
        _ = await window.keepUnsavedTextInDrafts()
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        window.moveDrafts(from: try VaultPath("Lecture.md"), to: try VaultPath("Renamed.md"))
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.path), [try VaultPath("Renamed.md")])
        XCTAssertEqual(drafts.first?.contents, Data("typed".utf8))
    }

    func testDeletingANoteForgetsItsDraftAndKeepsItsTextInFileRecovery() async throws {
        let vault = try makeVault(["Lecture.md": "saved", "Other.md": ""])
        let (window, _) = try await window(showing: "Other.md", in: vault)
        window.preferences.setEnabled(.fileRecovery, true)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let path = try VaultPath("Lecture.md")
        try await keepDraft("typed", of: path, in: vault, vaultIdentifier: vaultIdentifier)
        await window.forgetDrafts(inside: path)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts, [])
        let fileRecovery = try XCTUnwrap(window.fileRecovery)
        XCTAssertEqual(try fileRecovery.snapshots(for: path).map { snapshot in try fileRecovery.text(of: snapshot) }, ["typed"])
    }

    // MARK: Quitting (HUNT-081)

    /// The hunt's case: the note's folder was renamed elsewhere, so nothing can ever save it.
    /// Before, Save a Copy failed too and the Mac refused to quit, for good.
    func testSaveACopyWorksWhenTheNotesFolderIsGoneAndNothingThenHoldsQuitting() async throws {
        let vault = try makeVault(["Course/Week 1/Lecture.md": "saved", "Other.md": ""])
        let (window, note) = try await window(showing: "Course/Week 1/Lecture.md", in: vault)
        note.text = "typed"
        try FileManager.default.moveItem(at: vault.appendingPathComponent("Course"), to: vault.appendingPathComponent("Renamed"))
        do { try await note.save(); XCTFail("The file is gone.") } catch {}

        let copyPath = try await note.saveSeparateCopy()

        XCTAssertEqual(copyPath, try VaultPath("Course/Week 1/Lecture Graphite edits.md"))
        XCTAssertEqual(try text(of: copyPath.rawValue, in: vault), "typed")
        XCTAssertFalse(note.hasUnsavedChanges)
        XCTAssertFalse(note.hasExternalConflict)
        try await window.saveOpenDocuments()
    }

    func testACanvasCopyWorksWhenItsFolderIsGone() async throws {
        let vault = try makeVault(["Course/Board.canvas": #"{"nodes":[],"edges":[]}"#, "Other.md": ""])
        let window = try await openWindow(on: vault)
        await window.open(try VaultPath("Course/Board.canvas"))
        let canvas = try XCTUnwrap(window.tabDocuments.values.compactMap(\.canvasSession).first)
        canvas.isWriting = true
        XCTAssertNotNil(canvas.addTextCard())
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Course"))
        let copyPath = try await canvas.saveSeparateCopy()
        XCTAssertEqual(copyPath, try VaultPath("Course/Board Graphite edits.canvas"))
        XCTAssertFalse(canvas.hasUnsavedChanges)
    }

    /// A vault's own folder is not made again: it would come back empty beside the real one.
    /// The draft has the text, so quitting can still go ahead.
    /// BUG-SHELL-03 as the Mac's quit runs it: the save fails, the text goes to a draft, Graphite
    /// quits, and the next launch shows the text and says so. The file is not touched.
    func testQuittingWithTextThatCannotBeSavedKeepsItInADraftAndSaysSoOnReopening() async throws {
        let vault = try makeVault(["Folder/Lecture.md": "saved"])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let (window, note) = try await window(showing: "Folder/Lecture.md", in: vault)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        note.text = "typed"

        do { try await window.saveOpenDocuments(); XCTFail("A read-only folder takes no save.") } catch {}
        let isSafe = await window.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: true)
        XCTAssertTrue(isSafe, "Not safe would keep Graphite open.")
        XCTAssertTrue(QuitSaveDecision(outcome: .keptInDrafts).allowsTermination)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data("typed".utf8)])
        XCTAssertEqual(try text(of: "Folder/Lecture.md", in: vault), "saved")

        let (laterWindow, laterNote) = try await laterLaunchWindow(showing: "Folder/Lecture.md", vaultIdentifier: vaultIdentifier)
        XCTAssertEqual(laterNote.text, "typed")
        XCTAssertTrue(laterWindow.errorMessage?.contains("Lecture") == true, "The person is told the text came back.")
    }

    func testWhenTheVaultsOwnFolderIsGoneTheCopyFailsAndTheDraftKeepsTheText() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        let movedVault = vault.deletingLastPathComponent().appendingPathComponent(vault.lastPathComponent + " moved")
        addTeardownBlock { try? FileManager.default.removeItem(at: movedVault) }
        note.text = "typed"
        try FileManager.default.moveItem(at: vault, to: movedVault)

        do { _ = try await note.saveSeparateCopy(); XCTFail("There is nowhere to write it.") } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.path), "The old folder is not made again.")
        do { try await window.saveOpenDocuments(); XCTFail("The file is gone.") } catch {}
        let isSafe = await window.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: true)
        XCTAssertTrue(isSafe)
        XCTAssertEqual(QuitSaveDecision(outcome: .keptInDrafts).allowsTermination, true)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data("typed".utf8)])
    }

    /// Long names: the copy's name must fit, or the conflict has no way out (HUNT-098).
    func testSaveACopyOfANoteWithTheLongestNameAllowed() async throws {
        let longestStem = String(repeating: "日", count: 79) // 237 of the 239 bytes a typed name may have.
        XCTAssertNil(FileNameRules.problem(with: longestStem, isNote: true))
        let vault = try makeVault([longestStem + ".md": "saved"])
        let (_, note) = try await window(showing: longestStem + ".md", in: vault)
        note.text = "typed"
        try Data("other".utf8).write(to: vault.appendingPathComponent(longestStem + ".md"))
        await note.checkExternalChange()
        let copyPath = try await note.saveSeparateCopy()
        XCTAssertEqual(try text(of: copyPath.rawValue, in: vault), "typed")
        XCTAssertLessThanOrEqual(copyPath.name.utf8.count, 255)
        XCTAssertTrue(copyPath.name.hasSuffix(" Graphite edits.md"))
    }

    // MARK: Autosave trying again (HUNT-087)

    /// A failed autosave is tried again, waiting longer, without another keystroke; before,
    /// the text waited for one. It stops at a conflict.
    func testAFailedAutosaveIsTriedAgainUntilItReachesTheFile() async throws {
        let vault = try makeVault(["Folder/Lecture.md": "saved"])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let store = VaultStore(root: vault)
        let path = try VaultPath("Folder/Lecture.md")
        let note = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        note.text = "typed"
        do { try await note.save(); XCTFail("A read-only folder takes no save.") } catch {}

        var delays: [Duration] = []
        await note.autosave(after: .milliseconds(900)) { delay in
            delays.append(delay)
            // The disk is writable again from the third try.
            if delays.count == 3 { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        }

        XCTAssertEqual(delays, [.milliseconds(900), .seconds(2), .seconds(4)])
        XCTAssertFalse(note.hasUnsavedChanges)
        XCTAssertEqual(try text(of: "Folder/Lecture.md", in: vault), "typed")
    }

    func testAnAutosaveInConflictWaitsForThePersonsChoice() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let store = VaultStore(root: vault)
        let path = try VaultPath("Lecture.md")
        let note = try MarkdownSession(path: path, snapshot: try await store.read(path), store: store, didSave: { _ in })
        note.text = "typed"
        try Data("other".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        var sleepCount = 0
        await note.autosave(after: .milliseconds(900)) { _ in sleepCount += 1 }
        XCTAssertEqual(sleepCount, 1)
        XCTAssertTrue(note.hasExternalConflict)
    }

    func testRetryDelaysDoubleUpToTheirLimit() {
        let delays = (1...8).map { failureCount in AutosaveRetryPolicy.delay(afterConsecutiveFailures: failureCount) }
        XCTAssertEqual(delays, [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(32), .seconds(60), .seconds(60), .seconds(60)])
    }

    /// A canvas tries again too: before it stopped at the first failure (`try?`).
    func testAFailedCanvasAutosaveIsTriedAgain() async throws {
        let clock = ManualClock()
        let vault = try makeVault(["Folder/Board.canvas": #"{"nodes":[],"edges":[]}"#])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let store = VaultStore(root: vault)
        let path = try VaultPath("Folder/Board.canvas")
        let canvas = try CanvasSession(path: path, snapshot: try await store.read(path), store: store, clock: clock, deviceDefaults: device.defaults, didSave: { _ in })
        canvas.isWriting = true
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        XCTAssertNotNil(canvas.addTextCard())
        // The first autosave fails and a second waits on the clock, with no further edit.
        try await clock.awaitPendingSleepers()
        clock.advance(by: CanvasSession.autosaveDelay)
        try await waitUntil("the first save failed") { canvas.errorMessage != nil }
        XCTAssertTrue(canvas.hasUnsavedChanges)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try await clock.awaitPendingSleepers()
        clock.advance(by: AutosaveRetryPolicy.delay(afterConsecutiveFailures: 1))
        try await waitUntil("the second try saved") { !canvas.hasUnsavedChanges }
        XCTAssertFalse(canvas.hasUnsavedChanges, "The second try reached the file.")
    }

    // MARK: A deleted file

    /// What was typed while a note was being deleted stays in its tab. The deletion took its draft away, so quitting then
    /// lost it without a word.
    func testDeletingAFileKeepsTheDraftOfANoteStillOpenWithUnsavedText() async throws {
        let vault = try makeVault(["Folder/Lecture.md": "saved", "Folder/Closed.md": "saved"])
        let (window, note) = try await window(showing: "Folder/Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(window.currentVaultIdentifier)
        try await keepDraft("draft", of: try VaultPath("Folder/Closed.md"), in: vault, vaultIdentifier: vaultIdentifier)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Folder"))
        note.text = "typed"
        do { try await note.save(); XCTFail("The file is gone.") } catch {}

        await window.forgetDrafts(inside: try VaultPath("Folder"))

        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data("typed".utf8)])
    }

    // MARK: Conflict ending by itself (HUNT-097)

    func testTheConflictEndsAndTheTextIsSavedWhenTheFileGoesBackToItsVersion() async throws {
        let vault = try makeVault(["Lecture.md": "saved"])
        let (_, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "typed"
        try Data("other".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        XCTAssertTrue(note.hasExternalConflict)
        try Data("saved".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertNil(note.errorMessage)
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "typed")
    }

    // MARK: File recovery (HUNT-088)

    /// Another app's change replaces the last saved text: that text is copied even when a
    /// copy was taken a moment ago.
    func testAVersionReplacedByAnotherAppIsCopiedWhateverTheInterval() async throws {
        let vault = try makeVault(["Lecture.md": "first"])
        let (window, note) = try await window(showing: "Lecture.md", in: vault)
        window.preferences.setEnabled(.fileRecovery, true)
        let fileRecovery = try XCTUnwrap(window.fileRecovery)
        note.text = "second"
        try await note.save()
        note.text = "third"
        try await note.save() // Copies "second" only if the interval allows; "third" is in the file alone.
        try Data("from elsewhere".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        XCTAssertEqual(note.text, "from elsewhere")
        let path = try VaultPath("Lecture.md")
        try await waitUntil("the replaced version was kept") {
            try fileRecovery.snapshots(for: path).contains { snapshot in (try? fileRecovery.text(of: snapshot)) == "third" }
        }
    }

    // MARK: Helpers

    private func makeVault(_ files: [String: String]) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "DraftVault", for: self).root.resolvingSymlinksInPath()
        for (relativePath, contents) in files {
            let location = vault.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        return vault
    }

    private func openWindow(on vault: URL) async throws -> WorkspaceModel {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        return window
    }

    private func window(showing relativePath: String, in vault: URL) async throws -> (WorkspaceModel, MarkdownSession) {
        let window = try await openWindow(on: vault)
        await window.open(try VaultPath(relativePath))
        return (window, try XCTUnwrap(window.tabDocuments.values.compactMap(\.markdownSession).first))
    }

    /// The same device after the app ended: a new process's services and a window on the vault.
    private func laterLaunchWindow(showing relativePath: String, vaultIdentifier: UUID) async throws -> (WorkspaceModel, MarkdownSession) {
        processServices = device.makeServices()
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await window.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)
        await window.open(try VaultPath(relativePath))
        return (window, try XCTUnwrap(window.tabDocuments.values.compactMap(\.markdownSession).first))
    }

    /// A draft of a note that no tab shows, made over the file as it is.
    private func keepDraft(_ text: String, of path: VaultPath, in vault: URL, vaultIdentifier: UUID) async throws {
        let revision = try await VaultStore(root: vault).read(path).revision
        let draft = UnsavedDocumentDraft(path: path, contents: Data(text.utf8), baseRevision: revision, date: Date())
        let isKept = await processServices.unsavedDrafts.keep(draft, inVault: vaultIdentifier)
        XCTAssertTrue(isKept)
    }

    private func text(of relativePath: String, in vault: URL) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
