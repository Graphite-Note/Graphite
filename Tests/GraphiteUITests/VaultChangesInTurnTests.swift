/**
 * File: VaultChangesInTurnTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Moves and renames that wait for their turn: they go in order, act on what they were asked for, and none
 *              waits for ever behind one whose file provider does not answer.
 *
 * Authors: Bahey Shalash
 * Version: 0.41
 * Date: 30/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class VaultChangesInTurnTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    /// Whoever asks again as soon as a turn ends, such as a move of many items, does not go before one that waits.
    func testTurnsGoInTheOrderTheyWereAskedFor() async throws {
        let turns = VaultChangesInTurn()
        let (firstMayEnd, endFirst) = AsyncStream.makeStream(of: Void.self)
        var order: [String] = []
        let batch = Task { @MainActor in
            await turns.inTurn {
                order.append("first of the batch")
                for await _ in firstMayEnd {}
            }
            await turns.inTurn { order.append("second of the batch") }
        }
        try await waitUntil { order.count == 1 }
        let otherWindow = Task { @MainActor in
            order.append("asked")
            await turns.inTurn { order.append("other window") }
        }
        try await waitUntil { order.count == 2 }
        endFirst.finish()
        await batch.value
        await otherWindow.value
        XCTAssertEqual(order, ["first of the batch", "asked", "other window", "second of the batch"])
    }

    /// The renaming of a property waited for a move, and went on in the vault opened meanwhile.
    func testAPropertyRenamedAsTheVaultIsLeftIsNotRenamedInTheNextVault() async throws {
        let note = "---\nstatus: open\n---\n"
        let (workspace, firstVault) = try await makeWindowAndVault(files: ["Lecture.md": note, "Other.md": note])
        let secondVault = try makeVault(files: ["Its own.md": note])
        let presenter = FileHoldingPresenter(holding: firstVault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        let propertyRename = Task { @MainActor in await workspace.renameProperty("status", to: "state") }
        await Task.yield()
        try await workspace.openFolderAsVault(secondVault)
        try await waitUntil { workspace.indexScan.hasFinished }

        presenter.letGo()
        try await move.value
        await propertyRename.value

        XCTAssertEqual(try text(of: "Its own.md", in: secondVault), note)
        XCTAssertEqual(workspace.errorMessage, "“status” was not renamed, because its vault is no longer open here.")
    }

    /// Two questions about links open at once, in two windows. The second question's links were read after the typing was
    /// saved, and the first question's answer did not hear of it any more.
    func testAnAnswerUpdatesTheLinksTypedBeforeAnotherWindowAskedItsQuestion() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "", "B.md": "", "Linker.md": "[[A]] ", "Another.md": "[[B]]"])
        let otherWindow = try await openWindow(on: vault)
        for window in [workspace, otherWindow] { window.vaultSettings.updatesLinksAutomatically = false }
        await workspace.open(try VaultPath("Linker.md"))
        let linker = try XCTUnwrap(workspace.markdownSession)
        await workspace.rename(try VaultPath("A.md"), to: "A2")
        let question = try XCTUnwrap(workspace.linkUpdateQuestions.current)
        linker.text = "[[A]] typed"
        try await linker.save()
        await otherWindow.rename(try VaultPath("B.md"), to: "B2")
        XCTAssertNotNil(otherWindow.linkUpdateQuestions.current)

        await workspace.resolve(question, updatesLinks: true)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[[A2]] typed")
    }

    /// The item a waiting rename was asked for is deleted, and another note gets its name.
    func testARenameThatWaitsDoesNotTakeAnotherNoteMadeAtItsPath() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Draft.md": "old"])
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        let waitingRename = Task { @MainActor in await workspace.move(try VaultPath("Draft.md"), to: try VaultPath("Final.md")) }
        try await waitUntil { workspace.movesUnderWay.paths.contains(try VaultPath("Draft.md")) }
        await workspace.delete(try VaultPath("Draft.md"))
        try Data("new".utf8).write(to: vault.appendingPathComponent("Draft.md"))

        presenter.letGo()
        try await move.value
        let outcome = try await waitingRename.value

        XCTAssertNotEqual(outcome, .moved)
        XCTAssertEqual(try text(of: "Draft.md", in: vault), "new")
        XCTAssertFalse(exists("Final.md", in: vault))
    }

    /// The message said that Graphite was still reading the vault, which was the next one.
    func testAMoveWhoseVaultWasLeftWhileItWaitedSaysSo() async throws {
        let (workspace, firstVault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Draft.md": "old"])
        let secondVault = try makeVault(files: ["Draft.md": "of the second"])
        let presenter = FileHoldingPresenter(holding: firstVault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        let waitingRename = Task { @MainActor in await workspace.move(try VaultPath("Draft.md"), to: try VaultPath("Final.md")) }
        try await waitUntil { workspace.movesUnderWay.paths.contains(try VaultPath("Draft.md")) }
        try await workspace.openFolderAsVault(secondVault)
        workspace.indexScan.hasFinished = false

        presenter.letGo()
        try await move.value
        let outcome = try await waitingRename.value

        XCTAssertEqual(outcome, .refused(.vaultClosed(movedName: "Draft.md")))
        XCTAssertTrue(exists("Draft.md", in: firstVault))
        XCTAssertTrue(exists("Draft.md", in: secondVault))
    }

    /// A file provider that never answers a move held back every later one in all windows of the vault, and the saves of the
    /// notes linking to its item.
    func testAMoveThatIsNeverAnsweredHoldsUpNeitherTheOthersNorTheNotesLinkingToIt() async throws {
        let clock = ManualClock()
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Draft.md": "", "Linker.md": "[[Lecture]] [[Draft]] "], clock: clock)
        let otherWindow = try await openWindow(on: vault)
        for window in [workspace, otherWindow] { window.vaultSettings.updatesLinksAutomatically = true }
        await otherWindow.open(try VaultPath("Linker.md"))
        let linker = try XCTUnwrap(otherWindow.markdownSession)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        let waitingRename = Task { @MainActor in await otherWindow.move(try VaultPath("Draft.md"), to: try VaultPath("Final.md")) }
        try await waitUntil { otherWindow.movesUnderWay.paths.contains(try VaultPath("Draft.md")) }
        linker.text += "typed"
        XCTAssertNotNil(linker.moveHold)

        try await clock.awaitPendingSleepers()
        clock.advance(by: .seconds(10))
        let outcome = try await waitingRename.value

        XCTAssertEqual(outcome, .moved)
        XCTAssertTrue(presenter.isHoldingAWriter)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[[Lecture]] [[Final]] typed")
        XCTAssertNil(linker.errorMessage)

        // It is answered after all: the note linking to it is another by then, and is named.
        presenter.letGo()
        try await move.value
        XCTAssertTrue(exists("Renamed.md", in: vault))
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[[Lecture]] [[Final]] typed")
        XCTAssertTrue(workspace.errorMessage?.contains("Linker.md") == true)
    }

    /// A note in a folder whose move is never answered, with links that a later move changes: that move waited for the first
    /// one's notes, and every later move of the vault with it.
    func testAMoveThatIsNeverAnsweredHoldsUpNoLaterMoveThatChangesItsNotes() async throws {
        let clock = ManualClock()
        let (workspace, vault) = try await makeWindowAndVault(files: ["Folder/Open.md": "[[Draft]]", "Draft.md": ""], clock: clock)
        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.open(try VaultPath("Folder/Open.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Folder"))
        defer { presenter.letGo() }
        let unansweredMove = Task { @MainActor in await workspace.rename(try VaultPath("Folder"), to: "Work") }
        try await waitUntil("the move to reach the folder") { presenter.isHoldingAWriter }
        try await clock.awaitPendingSleepers()
        clock.advance(by: .seconds(10))
        let firstHold = try XCTUnwrap(note.moveHold)
        try await waitUntil("the others go on") { firstHold.isUnanswered }

        let outcome = await workspace.move(try VaultPath("Draft.md"), to: try VaultPath("Final.md"))

        XCTAssertEqual(outcome, .moved)
        XCTAssertTrue(note.moveHold === firstHold)
        presenter.letGo()
        try await unansweredMove.value
        XCTAssertEqual(try text(of: "Work/Open.md", in: vault), "[[Final]]")
    }

    /// Another window's note already asked about another app's version. The move put both together and saved them, unasked.
    func testANoteThatAsksAboutTwoVersionsGoesOnAskingAfterAMove() async throws {
        for (movedItem, notePathAfterwards) in [("Lecture.md", "Folder/Linker.md"), ("Folder", "Renamed/Linker.md")] {
            let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Folder/Linker.md": "Start.\n\n[[Lecture]]\n\nEnd."])
            workspace.vaultSettings.updatesLinksAutomatically = true
            let otherWindow = try await openWindow(on: vault)
            await otherWindow.open(try VaultPath("Folder/Linker.md"))
            let linker = try XCTUnwrap(otherWindow.markdownSession)
            linker.text += " Typed."
            try Data("Another app.\n\n[[Lecture]]\n\nEnd.".utf8).write(to: vault.appendingPathComponent("Folder/Linker.md"))
            await linker.checkExternalChange()
            XCTAssertTrue(linker.hasExternalConflict)

            await workspace.rename(try VaultPath(movedItem), to: "Renamed")

            XCTAssertTrue(linker.hasExternalConflict, movedItem)
            XCTAssertTrue(linker.text.hasPrefix("Start.") && linker.text.hasSuffix("End. Typed."), linker.text)
            let textInFile = try text(of: notePathAfterwards, in: vault)
            XCTAssertTrue(textInFile.hasPrefix("Another app.") && textInFile.hasSuffix("End."), textInFile)
        }
    }

    /// A folder and then a note, each renamed as its window left the vault: the note's links are found in the folder's new place.
    func testNamesKeptAsTheVaultIsLeftBothUpdateTheirLinks() async throws {
        let (workspace, firstVault) = try await makeWindowAndVault(files: ["Folder/Linker.md": "[[Lecture]]", "Lecture.md": ""])
        let secondVault = try makeVault(files: ["Note.md": ""])
        workspace.vaultSettings.updatesLinksAutomatically = true
        workspace.vaultLeaving.begin()
        workspace.indexScan.hasFinished = false
        await workspace.rename(try VaultPath("Folder"), to: "Work")
        await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed")
        try await workspace.openFolderAsVault(secondVault)
        await workspace.workUnderWay.changesAskedFor.waitUntilAllEnded()

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Work/Linker.md", in: firstVault), "[[Renamed]]")
    }

    /// A note typed in and saved in one window while another moves it: its links stayed on the old place, or the text went to a copy.
    func testTextTypedInAnotherWindowStaysInANoteWhoseLinksTheMoveChanges() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Folder/Lecture.md": "[other](../Other.md)", "Other.md": "", "Sub/In/Existing.md": ""])
        workspace.vaultSettings.updatesLinksAutomatically = true
        let otherWindow = try await openWindow(on: vault)
        await otherWindow.open(try VaultPath("Folder/Lecture.md"))
        let note = try XCTUnwrap(otherWindow.markdownSession)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Folder"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.move(try VaultPath("Folder"), into: try VaultPath("Sub/In")) }
        try await waitUntil("the move to reach the folder") { presenter.isHoldingAWriter }
        note.text = "[other](../Other.md) typed"
        let autosave = Task { @MainActor in try? await note.save() } // Refused when it comes before the new links; the move saves the text.
        presenter.letGo()
        try await move.value
        await autosave.value

        XCTAssertEqual(try text(of: "Sub/In/Folder/Lecture.md", in: vault), "[other](../../../Other.md) typed")
        XCTAssertFalse(exists("Sub/In/Folder/Lecture Graphite edits.md", in: vault))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertFalse(note.hasExternalConflict)
        await otherWindow.followExternalMove(from: vault.appendingPathComponent("Folder"), to: vault.appendingPathComponent("Sub/In/Folder"))
        XCTAssertTrue(otherWindow.openMarkdownSession(at: try VaultPath("Sub/In/Folder/Lecture.md")) === note)
        XCTAssertNil(otherWindow.errorMessage)
    }

    /// macOS reports no rename of which only the capitals change, and the file is found by its old name too: the tab of
    /// another window kept that name.
    func testATabFollowsARenameOfCapitalsInAnotherWindow() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Notes/readme.md": "text", "Other.md": ""])
        let otherWindow = try await openWindow(on: vault)
        await otherWindow.open(try VaultPath("Notes/readme.md"))
        let note = try XCTUnwrap(otherWindow.markdownSession)
        let earlierPath = try VaultPath("Notes/readme.md"), laterPath = try VaultPath("Notes/README.md")
        await workspace.rename(earlierPath, to: "README")
        try await waitUntil("the other window's tab has the new name") { otherWindow.layout.allTabs.compactMap(\.path) == [laterPath] }
        XCTAssertTrue(otherWindow.openMarkdownSession(at: try VaultPath("Notes/README.md")) === note)
        await workspace.undoLastFileAction()
        try await waitUntil("the other window's tab has the earlier name") { otherWindow.layout.allTabs.compactMap(\.path) == [earlierPath] }
        XCTAssertTrue(otherWindow.openMarkdownSession(at: try VaultPath("Notes/readme.md")) === note)

        // Another file put in the old place is still a save by replacing it.
        try Data("saved anew".utf8).write(to: vault.appendingPathComponent("Other.md"))
        await otherWindow.followExternalMove(from: vault.appendingPathComponent("Notes/readme.md"), to: vault.appendingPathComponent("Other.md"))
        XCTAssertEqual(otherWindow.layout.allTabs.compactMap(\.path), [try VaultPath("Notes/readme.md")])
    }

    /// Such a window is told of nothing, and hears from macOS that both names changed. The test reports it as well: now and
    /// then macOS's own report never comes.
    func testATabFollowsARenameOfCapitalsInAWindowOnAFolderAroundItsVault() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Course/readme.md": "text", "Other.md": ""])
        let innerWindow = try await openWindow(on: vault.appendingPathComponent("Course"))
        await innerWindow.open(try VaultPath("readme.md"))
        let laterPath = try VaultPath("README.md")
        await workspace.rename(try VaultPath("Course/readme.md"), to: "README")
        let folder = vault.appendingPathComponent("Course")
        await innerWindow.applyExternalChanges(ExternalChangeRefresh(changedLocations: [folder.appendingPathComponent("readme.md"), folder.appendingPathComponent("README.md")],
                                                                     root: folder, maximumFileCount: 200))
        try await waitUntil("the inner window's tab has the new name") { innerWindow.layout.allTabs.compactMap(\.path) == [laterPath] }
    }

    /// A move that waited for a save went on before it was told of it, with links planned from the text of before.
    func testWhoeverWaitsForASaveFindsItTold() async throws {
        let vault = try makeVault(files: ["Note.md": "", "Board.canvas": #"{"nodes":[{"id":"1","type":"text","text":"","x":0,"y":0,"width":9,"height":9}]}"#])
        let store = VaultStore(root: vault)
        let notePath = try VaultPath("Note.md"), canvasPath = try VaultPath("Board.canvas")
        var savedPaths: [VaultPath] = []
        let note = try MarkdownSession(path: notePath, snapshot: try await store.read(notePath), store: store) { path in savedPaths.append(path) }
        note.text = "typed"
        let noteSave = Task { @MainActor in try await note.save() }
        let waitingForNote = Task { @MainActor in
            XCTAssertTrue(note.isSaving)
            try await note.save()
            return savedPaths
        }
        try await noteSave.value
        let pathsToldWithNote = try await waitingForNote.value
        XCTAssertEqual(pathsToldWithNote, [notePath])

        let canvas = try CanvasSession(path: canvasPath, snapshot: try await store.read(canvasPath), store: store, clock: LiveApplicationClock(),
                                       deviceDefaults: device.defaults) { path in savedPaths.append(path) }
        canvas.isWriting = true
        canvas.perform([.setText("typed", nodeIdentifier: "1")], named: "Edit Text")
        let canvasSave = Task { @MainActor in try await canvas.save() }
        let waitingForCanvas = Task { @MainActor in
            XCTAssertTrue(canvas.isSaving)
            try await canvas.save()
            return savedPaths
        }
        try await canvasSave.value
        let pathsToldWithCanvas = try await waitingForCanvas.value
        XCTAssertEqual(pathsToldWithCanvas, [notePath, canvasPath])
    }

    // MARK: Helpers

    private func makeVault(files: [String: String]) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "TurnsVault", for: self).root.resolvingSymlinksInPath()
        for (relativePath, contents) in files {
            let location = vault.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        return vault
    }

    private func makeWindowAndVault(files: [String: String], clock: any ApplicationClock = LiveApplicationClock()) async throws -> (WorkspaceModel, URL) {
        let vault = try makeVault(files: files)
        return (try await openWindow(on: vault, clock: clock), vault)
    }

    private func openWindow(on vault: URL, clock: any ApplicationClock = LiveApplicationClock()) async throws -> WorkspaceModel {
        let window = WorkspaceModel(processServices: processServices, clock: clock)
        try await window.openFolderAsVault(vault)
        try await waitUntil { window.indexScan.hasFinished }
        return window
    }

    private func text(of relativePath: String, in vault: URL) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func exists(_ relativePath: String, in vault: URL) -> Bool {
        FileManager.default.fileExists(atPath: vault.appendingPathComponent(relativePath).path)
    }
}
