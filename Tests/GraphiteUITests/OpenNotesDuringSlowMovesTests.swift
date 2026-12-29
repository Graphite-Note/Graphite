/**
 * File: OpenNotesDuringSlowMovesTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: What a move that takes long, or never ends, does to open notes: typing is on disk meanwhile, nothing
 *              waits without limit, another note's unsaved text at the new path is kept apart, and a vault opened
 *              meanwhile is left alone (HUNT-093).
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Holds a coordinated move of a file until told to let go, as a file provider that does not answer does.
/// The lock synchronizes the presenter's queue with the test.
final class FileHoldingPresenter: NSObject, NSFilePresenter, @unchecked Sendable {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let lock = NSLock()
    private var writer: (@Sendable ((@Sendable () -> Void)?) -> Void)?
    private var hasLetGo = false

    init(holding location: URL) {
        presentedItemURL = location.resolvingSymlinksInPath()
        super.init()
        presentedItemOperationQueue.maxConcurrentOperationCount = 1
        NSFileCoordinator.addFilePresenter(self)
    }

    var isHoldingAWriter: Bool {
        lock.withLock { writer != nil }
    }

    func relinquishPresentedItem(toWriter writer: @escaping @Sendable ((@Sendable () -> Void)?) -> Void) {
        let letGoAlready = lock.withLock {
            if !hasLetGo { self.writer = writer }
            return hasLetGo
        }
        if letGoAlready { writer(nil) }
        // A test that goes wrong fails rather than waiting for ever.
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { self.letGo() }
    }

    func letGo() {
        let (isFirstTime, waitingWriter) = lock.withLock {
            defer {
                hasLetGo = true
                writer = nil
            }
            return (!hasLetGo, writer)
        }
        waitingWriter?(nil)
        if isFirstTime { NSFileCoordinator.removeFilePresenter(self) }
    }
}

@MainActor
final class OpenNotesDuringSlowMovesTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    // MARK: Typing during a slow move

    /// The text is on disk while the move runs, so a crash or a power cut loses nothing.
    func testTextASaveWaitsWithIsInADraftWhileTheMoveRuns() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "saved", "Other.md": ""])
        let note = try await open("Lecture.md", in: workspace)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }

        note.text = "typed during the move"
        let autosave = Task { @MainActor in try await note.save() }

        try await waitUntil("the draft to reach the disk") {
            await self.processServices.unsavedDrafts.drafts(inVault: vaultIdentifier).map(\.contents) == [Data("typed during the move".utf8)]
        }
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "saved", "The file is not written while it moves.")

        presenter.letGo()
        try await move.value
        try await autosave.value
        XCTAssertEqual(note.path, try VaultPath("Renamed.md"))
        XCTAssertEqual(try text(of: "Renamed.md", in: vault), "typed during the move")
        XCTAssertFalse(exists("Lecture.md", in: vault))
        let draftsAfterTheMove = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertTrue(draftsAfterTheMove.isEmpty, "The text reached the file, so the draft goes.")
    }

    /// A move that does not end: the save gives up with a message and the text in its draft, and
    /// the old path is not written. Once the move does end, the note goes on at the new place.
    func testASaveGivesUpOnAMoveThatDoesNotEndAndNeverWritesTheOldPath() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "saved", "Other.md": ""])
        let note = try await open("Lecture.md", in: workspace)
        note.longestWaitForMove = .milliseconds(50)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        note.text = "typed during the move"

        do {
            try await note.save()
            XCTFail("The save does not go on waiting.")
        } catch {
            XCTAssertEqual(note.errorMessage, MarkdownSession.stillMovingMessage)
            XCTAssertEqual(error as? GraphiteError, .unavailable(MarkdownSession.stillMovingMessage))
        }
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "saved")
        var drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data("typed during the move".utf8)])
        XCTAssertTrue(note.isSaving, "The hold stays, so no later save aims at the old path.")

        // A later try does not wait the limit again, whatever the limit is by then.
        note.longestWaitForMove = .zero
        do {
            try await note.save()
            XCTFail("The move still runs.")
        } catch { XCTAssertEqual(error as? GraphiteError, .unavailable(MarkdownSession.stillMovingMessage)) }

        presenter.letGo()
        try await move.value
        XCTAssertEqual(note.path, try VaultPath("Renamed.md"))
        XCTAssertEqual(try text(of: "Renamed.md", in: vault), "typed during the move")
        XCTAssertFalse(exists("Lecture.md", in: vault))
        XCTAssertNil(note.errorMessage, "The message goes with the hold.")
        drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertTrue(drafts.isEmpty)
    }

    /// With nothing to write, nothing waits: another note opens in the tab and the app goes on.
    func testOpeningAnotherNoteDoesNotWaitWithNothingUnsaved() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "saved", "Other.md": "other"])
        _ = try await open("Lecture.md", in: workspace)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }

        let other = try await open("Other.md", in: workspace)

        XCTAssertEqual(other.text, "other")
        XCTAssertTrue(presenter.isHoldingAWriter, "It opened while the move was still waiting.")
        presenter.letGo()
        try await move.value
        XCTAssertTrue(exists("Renamed.md", in: vault))
    }

    /// The note shown until then waited for the move, and the one chosen was looked for at its old place afterwards.
    func testANoteOpenedWhileItsFolderIsRenamedOpensAtItsNewPlace() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Course/First.md": "first", "Course/Second.md": "second"])
        let firstNote = try await open("Course/First.md", in: workspace)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Course"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Course"), to: "Archive") }
        try await waitUntil("the move to reach the folder") { presenter.isHoldingAWriter }
        firstNote.text = "first, typed"

        let opening = Task { @MainActor in await workspace.open(try VaultPath("Course/Second.md")) }
        try await waitUntil("the tab to wait for the move") { workspace.tabDocuments.values.contains(where: \.isOpening) }
        presenter.letGo()
        try await move.value
        let tabID = try await opening.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertNotNil(tabID)
        XCTAssertEqual(workspace.selection, try VaultPath("Archive/Second.md"))
        XCTAssertEqual(workspace.markdownSession?.path, try VaultPath("Archive/Second.md"))
        XCTAssertEqual(try text(of: "Archive/First.md", in: vault), "first, typed")
    }

    /// The file has moved, and the links to it are still being rewritten: the file list shows it at its old place.
    func testANoteOpenedWhileTheLinksToItAreRewrittenOpensAtItsNewPlace() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "text", "Linker.md": "[[Lecture]]", "Other.md": "other"])
        workspace.vaultSettings.updatesLinksAutomatically = true
        _ = try await open("Other.md", in: workspace)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Linker.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the linking note") { presenter.isHoldingAWriter }
        XCTAssertFalse(exists("Lecture.md", in: vault))

        let opening = Task { @MainActor in await workspace.open(try VaultPath("Lecture.md")) }
        try await waitUntil("the tab to look for the note") { workspace.tabDocuments.values.contains(where: \.isOpening) }
        presenter.letGo()
        try await move.value
        _ = try await opening.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection, try VaultPath("Renamed.md"))
        XCTAssertEqual(workspace.markdownSession?.text, "text")
    }

    /// The new tab waits behind the one in front for its file. Read again from the new place, it stayed there.
    func testANoteOpenedInANewTabWhileTheLinksToItAreRewrittenComesToTheFront() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "text", "Linker.md": "[[Lecture]]", "Other.md": "other"])
        workspace.vaultSettings.updatesLinksAutomatically = true
        _ = try await open("Other.md", in: workspace)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Linker.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the linking note") { presenter.isHoldingAWriter }

        let opening = Task { @MainActor in await workspace.open(try VaultPath("Lecture.md"), placement: .newTab) }
        try await waitUntil("the tab to look for the note") { workspace.tabDocuments.values.contains(where: \.isOpening) }
        presenter.letGo()
        try await move.value
        _ = try await opening.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.layout.allTabs.count, 2)
        XCTAssertEqual(workspace.selection, try VaultPath("Renamed.md"))
    }

    /// Leaving the vault with text a stuck move holds is refused with the reason, and the text is safe.
    func testAVaultSwitchIsRefusedWithAMessageWhileUnsavedTextWaitsForAMove() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "saved", "Other.md": ""])
        let otherVault = try makeVault(files: ["Other vault note.md": "x"])
        let note = try await open("Lecture.md", in: workspace)
        note.longestWaitForMove = .milliseconds(50)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        note.text = "typed during the move"

        do {
            try await workspace.openFolderAsVault(otherVault)
            XCTFail("The vault with the text stays open.")
        } catch { XCTAssertEqual(error as? GraphiteError, .unavailable(MarkdownSession.stillMovingMessage)) }

        XCTAssertEqual(workspace.currentVaultIdentifier, vaultIdentifier)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(drafts.map(\.contents), [Data("typed during the move".utf8)])
        presenter.letGo()
        try await move.value
        XCTAssertEqual(try text(of: "Renamed.md", in: vault), "typed during the move")
    }

    /// Text typed in a note whose own links the move rewrites stays in it, with those links and the undo history: it went to
    /// a copy, and the tab read the note again. Its draft goes, or the text would be shown a second time later.
    func testTextTypedWhileTheMoveRewritesTheNotesOwnLinksStaysInTheNote() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "[other](Other.md)", "Other.md": "", "Sub/Existing.md": ""])
        workspace.vaultSettings.updatesLinksAutomatically = true
        let note = try await open("Lecture.md", in: workspace)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.move(try VaultPath("Lecture.md"), into: try VaultPath("Sub")) }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        note.text = "[other](Other.md) typed"
        let autosave = Task { @MainActor in try await note.save() }
        try await waitUntil("the draft to reach the disk") {
            await !self.processServices.unsavedDrafts.drafts(inVault: vaultIdentifier).isEmpty
        }

        presenter.letGo()
        try await move.value
        _ = try? await autosave.value // Refused when it comes before the new links are taken in; the move saves the text.

        XCTAssertEqual(try text(of: "Sub/Lecture.md", in: vault), "[other](../Other.md) typed")
        XCTAssertFalse(exists("Sub/Lecture Graphite edits.md", in: vault))
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertTrue(drafts.isEmpty, "Left: \(drafts.map(\.path))")
        XCTAssertTrue(workspace.openMarkdownSession(at: try VaultPath("Sub/Lecture.md")) === note)
        XCTAssertEqual(note.text, "[other](../Other.md) typed")
        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertNil(workspace.errorMessage)
    }

    // MARK: A note moved to the path of another open note

    /// A tab holds text of a file another app deleted, and another app renames a second note to
    /// that name. The two were made one text, so each overwrote the other, and a save lost a draft.
    func testANoteMovedToThePathOfAnOpenNoteStaysApartFromIt() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "a saved", "B.md": "b saved"])
        let moved = try await open("A.md", in: workspace)
        let stale = try await open("B.md", in: workspace, placement: .newTab)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        stale.text = "b typed"
        let isKept = await stale.keepUnsavedTextInDraft()
        XCTAssertTrue(isKept)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("B.md"))
        try FileManager.default.moveItem(at: vault.appendingPathComponent("A.md"), to: vault.appendingPathComponent("B.md"))

        await workspace.followExternalMove(from: vault.appendingPathComponent("A.md"), to: vault.appendingPathComponent("B.md"))

        XCTAssertTrue(moved.siblings.isEmpty, "The moved note is not one text with the other.")
        XCTAssertEqual(moved.path, try VaultPath("B.md"))
        // The file is written first; the session, its tab and the message follow it.
        try await waitUntil("the other note's tab to go on with its copy") {
            self.exists("B Graphite edits.md", in: vault) && stale.path.rawValue == "B Graphite edits.md"
                && workspace.errorMessage?.contains("B Graphite edits.md") == true
        }
        XCTAssertEqual(try text(of: "B Graphite edits.md", in: vault), "b typed")
        XCTAssertEqual(stale.path, try VaultPath("B Graphite edits.md"), "Its tab goes on with the copy, with its undo history.")
        XCTAssertEqual(workspace.tabDocuments.values.first { document in document.markdownSession === stale }?.loadedPath, stale.path)
        XCTAssertTrue(workspace.layout.allTabs.contains { tab in tab.path == stale.path })
        XCTAssertTrue(workspace.errorMessage?.contains("B Graphite edits.md") == true, workspace.errorMessage ?? "")

        moved.text = "a typed"
        XCTAssertEqual(stale.text, "b typed", "Typing in one does not reach the other.")
        stale.text = "b typed more"
        XCTAssertEqual(moved.text, "a typed")
        try await moved.save()
        try await stale.save()
        XCTAssertEqual(try text(of: "B.md", in: vault), "a typed")
        XCTAssertEqual(try text(of: "B Graphite edits.md", in: vault), "b typed more")
        try await waitUntil("no draft to be left") {
            await self.processServices.unsavedDrafts.drafts(inVault: vaultIdentifier).isEmpty
        }
    }

    /// Graphite's own rename saves every open note first, so with that tab's text unsaved it is refused and nothing merges.
    func testARenameToTheNameOfAGoneNoteWithUnsavedTextIsRefused() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "a saved", "B.md": "b saved"])
        let moved = try await open("A.md", in: workspace)
        let stale = try await open("B.md", in: workspace, placement: .newTab)
        stale.text = "b typed"
        try FileManager.default.removeItem(at: vault.appendingPathComponent("B.md"))

        await workspace.rename(try VaultPath("A.md"), to: "B")

        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(moved.path, try VaultPath("A.md"))
        XCTAssertEqual(try text(of: "A.md", in: vault), "a saved")
        XCTAssertEqual(stale.text, "b typed")
        XCTAssertTrue(moved.siblings.isEmpty)
    }

    /// With nothing unsaved in that tab, Graphite's own rename goes ahead, and the tab shows the moved note.
    func testARenameToTheNameOfAGoneNoteTakesItsTabWithNothingToKeep() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "a saved", "B.md": "b saved"])
        let moved = try await open("A.md", in: workspace)
        let stale = try await open("B.md", in: workspace, placement: .newTab)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("B.md"))

        await workspace.rename(try VaultPath("A.md"), to: "B")
        try await waitUntil("the other tab to go") { !workspace.tabDocuments.values.contains { document in document.markdownSession === stale } }

        XCTAssertTrue(moved.siblings.isEmpty)
        XCTAssertEqual(moved.text, "a saved")
        XCTAssertEqual(try text(of: "B.md", in: vault), "a saved")
    }

    /// A draft of each note: neither replaces the other, however the move's own draft goes.
    func testTheDraftsOfBothNotesSurvive() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Folder/A.md": "a saved", "Folder/B.md": "b saved"])
        let folder = vault.appendingPathComponent("Folder")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let moved = try await open("Folder/A.md", in: workspace)
        let stale = try await open("Folder/B.md", in: workspace, placement: .newTab)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        await Task {}.value // The save of the tab the second one covers goes first: it would write what is typed next.
        moved.text = "a typed"
        stale.text = "b typed"
        var isKept = await moved.keepUnsavedTextInDraft()
        XCTAssertTrue(isKept)
        isKept = await stale.keepUnsavedTextInDraft()
        XCTAssertTrue(isKept)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("B.md"))
        try FileManager.default.moveItem(at: folder.appendingPathComponent("A.md"), to: folder.appendingPathComponent("B.md"))
        // A folder that takes no new file: neither the copy nor the moved note's save can be written.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)

        await workspace.followExternalMove(from: folder.appendingPathComponent("A.md"), to: folder.appendingPathComponent("B.md"))
        try await waitUntil("the failure to show in the note's banner") { stale.errorMessage != nil }

        XCTAssertEqual(stale.errorMessage, MarkdownSession.lostFileMessage)
        let drafts = await processServices.unsavedDrafts.drafts(inVault: vaultIdentifier)
        XCTAssertEqual(Set(drafts.map(\.contents)), [Data("a typed".utf8), Data("b typed".utf8)])
        XCTAssertEqual(try text(of: "Folder/B.md", in: vault), "a saved", "Nothing the other note holds reaches the file.")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try await stale.save()
        XCTAssertEqual(try text(of: "Folder/B Graphite edits.md", in: vault), "b typed")
        try await moved.save()
        XCTAssertEqual(try text(of: "Folder/B.md", in: vault), "a typed")
        try await waitUntil("no draft to be left") {
            await self.processServices.unsavedDrafts.drafts(inVault: vaultIdentifier).isEmpty
        }
    }

    /// A tab at that path with nothing of its own to keep shows the moved note.
    func testATabWithNothingToKeepShowsTheMovedNote() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "a saved", "B.md": "b saved"])
        let moved = try await open("A.md", in: workspace)
        let stale = try await open("B.md", in: workspace, placement: .newTab)
        moved.text = "a typed"
        try FileManager.default.removeItem(at: vault.appendingPathComponent("B.md"))
        try FileManager.default.moveItem(at: vault.appendingPathComponent("A.md"), to: vault.appendingPathComponent("B.md"))

        await workspace.followExternalMove(from: vault.appendingPathComponent("A.md"), to: vault.appendingPathComponent("B.md"))
        try await waitUntil("the other tab to go") { !workspace.tabDocuments.values.contains { document in document.markdownSession === stale } }

        // The change of its file can reach it before the move does: then it has read the file, which is right with nothing to keep.
        XCTAssertTrue(["b saved", "a saved"].contains(stale.text), "It took none of what was typed in the moved note: \(stale.text)")
        XCTAssertEqual(workspace.layout.allTabs.filter { tab in tab.path == moved.path }.count, 1)
        XCTAssertFalse(exists("B Graphite edits.md", in: vault))
        XCTAssertEqual(try text(of: "B.md", in: vault), "a typed")
    }

    // MARK: Two moves at once

    /// Both are linked from the same note: the second waits for the first to have written its links there.
    func testMovesAskedForAtTheSameTimeBothUpdateTheirLinks() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "", "B.md": "", "New/C.md": "", "Linker.md": "[a](A.md) [b](B.md)"])
        workspace.vaultSettings.updatesLinksAutomatically = true
        let moves = ["A.md", "B.md"].map { name in
            Task { @MainActor in await workspace.move(try VaultPath(name), to: try VaultPath("New/" + name)) }
        }
        for move in moves {
            let outcome = try await move.value
            XCTAssertEqual(outcome, .moved)
        }

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[a](New/A.md) [b](New/B.md)")
    }

    /// The first asks whether to update links. The second waits behind the question and moves after its answer.
    func testAMoveAskedForWithOneThatAsksAboutLinksWaitsForTheAnswer() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "", "B.md": "", "New/C.md": "", "Linker.md": "[a](A.md) [b](B.md)"])
        workspace.vaultSettings.updatesLinksAutomatically = false
        let moves = ["A.md", "B.md"].map { name in
            Task { @MainActor in await workspace.move(try VaultPath(name), to: try VaultPath("New/" + name)) }
        }
        var outcomes: [FileMoveOutcome] = []
        for move in moves { outcomes.append(try await move.value) }
        XCTAssertEqual(outcomes, [.awaitingAnswer, .queued])

        await workspace.resolve(try XCTUnwrap(workspace.linkUpdateQuestions.current), updatesLinks: true)
        await workspace.resolve(try XCTUnwrap(workspace.linkUpdateQuestions.current), updatesLinks: true)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[a](New/A.md) [b](New/B.md)")
    }

    /// The second was refused as "no longer in the vault": its folder had another name by its turn.
    func testANoteRenamedWhileItsFolderIsRenamedIsFoundAtItsNewPlace() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Folder/A.md": "a", "Folder/B.md": "b", "Linker.md": "[a](Folder/A.md) [b](Folder/B.md)"])
        workspace.vaultSettings.updatesLinksAutomatically = true
        let folderMove = Task { @MainActor in await workspace.move(try VaultPath("Folder"), to: try VaultPath("Work")) }
        let noteMove = Task { @MainActor in await workspace.move(try VaultPath("Folder/A.md"), to: try VaultPath("Folder/A2.md")) }
        let outcomes = [try await folderMove.value, try await noteMove.value]
        XCTAssertEqual(outcomes, [.moved, .moved])
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[a](Work/A2.md) [b](Work/B.md)")

        // The same while the first asks about links.
        workspace.vaultSettings.updatesLinksAutomatically = false
        await workspace.rename(try VaultPath("Work"), to: "Home")
        await workspace.rename(try VaultPath("Work/B.md"), to: "B2")
        await workspace.resolve(try XCTUnwrap(workspace.linkUpdateQuestions.current), updatesLinks: true)
        await workspace.resolve(try XCTUnwrap(workspace.linkUpdateQuestions.current), updatesLinks: true)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[a](Home/A2.md) [b](Home/B2.md)")
    }

    func testMovesInTwoWindowsAtTheSameTimeBothUpdateTheirLinks() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["A.md": "", "B.md": "", "New/C.md": "", "Linker.md": "[a](A.md) [b](B.md)"])
        let otherWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        try await waitUntil { otherWindow.indexScan.hasFinished }
        for window in [workspace, otherWindow] { window.vaultSettings.updatesLinksAutomatically = true }
        let firstMove = Task { @MainActor in await workspace.move(try VaultPath("A.md"), to: try VaultPath("New/A.md")) }
        let secondMove = Task { @MainActor in await otherWindow.move(try VaultPath("B.md"), to: try VaultPath("New/B.md")) }
        let outcomes = [try await firstMove.value, try await secondMove.value]

        XCTAssertEqual(outcomes, [.moved, .moved])
        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(otherWindow.errorMessage)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[a](New/A.md) [b](New/B.md)")
    }

    // MARK: Typing in a note that links to what moves

    /// The links were read before the typing was saved, and stayed on the old name with "it changed elsewhere in the meantime".
    func testLinksAreUpdatedInANoteTypedInWhileTheMoveRuns() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Linker.md": "[[Lecture]] "])
        workspace.vaultSettings.updatesLinksAutomatically = true
        let linker = try await open("Linker.md", in: workspace)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        linker.text = "[[Lecture]] typed"
        let autosave = Task { @MainActor in try? await linker.save() } // Refused by the new link when it comes after it, and made again.
        presenter.letGo()
        try await move.value
        await autosave.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(linker.errorMessage)
        XCTAssertEqual(linker.text, "[[Renamed]] typed")
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[[Renamed]] typed")
    }

    func testLinksAreUpdatedInANoteTypedInWhileTheMoveAsksAboutThem() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Linker.md": "[[Lecture]] ", "Other.md": ""])
        workspace.vaultSettings.updatesLinksAutomatically = false
        let linker = try await open("Linker.md", in: workspace)
        await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed")
        let question = try XCTUnwrap(workspace.linkUpdateQuestions.current)
        linker.text = "[[Lecture]] and [[Lecture|again]]"
        try await linker.save()
        await workspace.resolve(question, updatesLinks: true)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(linker.text, "[[Renamed]] and [[Renamed|again]]")
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[[Renamed]] and [[Renamed|again]]")
    }

    /// The other window's note was read anew only a second later, and a word typed until then asked which version to keep.
    func testAnotherWindowsNoteHasTheNewLinkAsSoonAsTheMoveIsDone() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Linker.md": "[[Lecture]] "])
        let otherWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        try await waitUntil { otherWindow.indexScan.hasFinished }
        workspace.vaultSettings.updatesLinksAutomatically = true
        let linker = try await open("Linker.md", in: otherWindow)
        await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed")

        XCTAssertEqual(linker.text, "[[Renamed]] ")
        linker.text += "typed"
        try await linker.save()
        XCTAssertFalse(linker.hasExternalConflict)
        XCTAssertEqual(try text(of: "Linker.md", in: vault), "[[Renamed]] typed")
    }

    // MARK: A window on a vault and another on a folder of it

    /// Only the window of the course shows the note. It went on at the old place until that window heard of the move, and the
    /// move's new links had changed the file by then: what was typed went to a copy.
    func testANoteOfAVaultInsideThisOneTypedInWhileItMovesGoesOnWithItsNewLinks() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Other.md": "", "Course/Lecture.md": "[other](../Other.md)", "Course/Week/Plan.md": ""])
        let courseWindow = try await makeWindow(onFolder: "Course", of: vault)
        try await checkTypingDuringAMove(of: "Course/Lecture.md", into: "Course/Week", in: workspace, of: vault, noteWindow: courseWindow,
                                         notePath: "Lecture.md", movedNotePath: "Week/Lecture.md", textAtTheEnd: "[other](../../Other.md) typed")
    }

    func testANoteOfAVaultAroundThisOneTypedInWhileItMovesGoesOnWithItsNewLinks() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Course/Lecture.md": "[other](Other.md)", "Course/Other.md": "", "Course/Week/Plan.md": ""])
        let courseWindow = try await makeWindow(onFolder: "Course", of: vault)
        try await checkTypingDuringAMove(of: "Lecture.md", into: "Week", in: courseWindow, of: vault.appendingPathComponent("Course"), noteWindow: workspace,
                                         notePath: "Course/Lecture.md", movedNotePath: "Course/Week/Lecture.md", textAtTheEnd: "[other](../Other.md) typed")
    }

    /// The course's window cannot show the note's new place, so the text typed stays in the note, which says that its file is gone.
    func testANoteThatLeavesTheVaultOfItsWindowKeepsWhatIsTyped() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Course/Lecture.md": "saved", "Archive/Plan.md": ""])
        let courseWindow = try await makeWindow(onFolder: "Course", of: vault)
        workspace.vaultSettings.updatesLinksAutomatically = true
        let note = try await open("Lecture.md", in: courseWindow)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Course/Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.move(try VaultPath("Course/Lecture.md"), into: try VaultPath("Archive")) }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        note.text = "saved and typed"
        presenter.letGo()
        try await move.value
        _ = try? await note.save() // Its file is gone from the course.

        XCTAssertEqual(note.text, "saved and typed")
        XCTAssertTrue(note.hasUnsavedChanges)
        XCTAssertEqual(try text(of: "Archive/Lecture.md", in: vault), "saved")
        XCTAssertFalse(exists("Course/Lecture.md", in: vault), "The old place is not written.")
    }

    private func makeWindow(onFolder folder: String, of vault: URL) async throws -> WorkspaceModel {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault.appendingPathComponent(folder, isDirectory: true))
        try await waitUntil { window.indexScan.hasFinished }
        return window
    }

    /// `window` moves `path`, a path in its `vault`, while text is typed in the note, which only `noteWindow` shows.
    private func checkTypingDuringAMove(of path: String, into folder: String, in window: WorkspaceModel, of vault: URL, noteWindow: WorkspaceModel,
                                        notePath: String, movedNotePath: String, textAtTheEnd: String) async throws {
        window.vaultSettings.updatesLinksAutomatically = true
        let note = try await open(notePath, in: noteWindow)
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent(path))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await window.move(try VaultPath(path), into: try VaultPath(folder)) }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        note.text += " typed"
        let autosave = Task { @MainActor in try? await note.save() } // Refused when it comes before the new links are taken in.
        presenter.letGo()
        try await move.value
        await autosave.value
        // As the note's window hears of the move from the disk.
        let newLocation = vault.appendingPathComponent(folder).appendingPathComponent("Lecture.md")
        await noteWindow.followExternalMove(from: vault.appendingPathComponent(path), to: newLocation)

        let shownNote = try XCTUnwrap(noteWindow.openMarkdownSession(at: try VaultPath(movedNotePath)))
        XCTAssertTrue(shownNote === note)
        XCTAssertEqual(note.text, textAtTheEnd)
        try await note.save()
        XCTAssertFalse(note.hasExternalConflict)
        XCTAssertEqual(try String(contentsOf: newLocation, encoding: .utf8), textAtTheEnd)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: newLocation.deletingLastPathComponent().path).sorted(), ["Lecture.md", "Plan.md"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(path).path))
        XCTAssertNil(noteWindow.errorMessage)
    }

    // MARK: An open canvas

    /// A deleted card comes back after what it shows, and the canvas itself, were renamed, in this window or another.
    func testACanvasKeepsItsUndoWhenItOrWhatItShowsIsRenamed() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Folder/A.md": "a", "Folder/B.md": "b", "Board.canvas": """
            {"nodes":[{"id":"a","type":"file","file":"Folder/A.md","x":0,"y":0,"width":200,"height":100},
            {"id":"b","type":"file","file":"Folder/B.md","x":300,"y":0,"width":200,"height":100}],"edges":[]}
            """])
        let otherWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await otherWindow.openFolderAsVault(vault)
        try await waitUntil { otherWindow.indexScan.hasFinished }
        for window in [workspace, otherWindow] { window.vaultSettings.updatesLinksAutomatically = true }
        await workspace.open(try VaultPath("Board.canvas"))
        let canvas = try XCTUnwrap(workspace.canvasSession)
        canvas.isWriting = true
        XCTAssertTrue(canvas.perform([.remove(nodeIdentifiers: ["a"], edgeIdentifiers: [])], named: "Delete"))

        await workspace.rename(try VaultPath("Folder/B.md"), to: "B2")
        await workspace.rename(try VaultPath("Board.canvas"), to: "Map")
        await otherWindow.rename(try VaultPath("Folder"), to: "Work")

        XCTAssertTrue(workspace.canvasSession === canvas, "The tab goes on with the canvas it showed.")
        XCTAssertTrue(canvas.isWriting)
        canvas.undoManager.undo()
        XCTAssertNil(canvas.errorMessage)
        XCTAssertEqual(canvas.file.nodes.map(\.content), [.file(path: "Work/A.md", subpath: nil), .file(path: "Work/B2.md", subpath: nil)])
        try await canvas.save()
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Map.canvas")), canvas.file.data)
        canvas.undoManager.redo()
        XCTAssertEqual(canvas.file.nodes.map(\.content), [.file(path: "Work/B2.md", subpath: nil)])
    }

    // MARK: An open base

    /// Its edits are undone in a note renamed since, and a base renamed itself keeps its view and its edits.
    /// The cards kept the old path, with "it changed elsewhere in the meantime", when the canvas was saved before the move got to it.
    func testACanvasTypedInAndSavedWhileTheMoveRunsHasTheNewPathsAndTheText() async throws {
        let (workspace, vault) = try await makeWindowAndVault(files: ["Lecture.md": "", "Board.canvas": """
        {"nodes":[{"id":"a","type":"file","file":"Lecture.md","x":0,"y":0,"width":200,"height":100},\
        {"id":"t","type":"text","text":"See [[Lecture]]","x":300,"y":0,"width":200,"height":100},\
        {"id":"g","type":"text","text":"Gone [[Lecture|that one]]","x":600,"y":0,"width":200,"height":100}],"edges":[]}
        """])
        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.open(try VaultPath("Board.canvas"))
        let canvas = try XCTUnwrap(workspace.canvasSession)
        canvas.isWriting = true
        XCTAssertTrue(canvas.perform([.remove(nodeIdentifiers: ["g"], edgeIdentifiers: [])], named: "Delete"))
        let presenter = FileHoldingPresenter(holding: vault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        canvas.beginEditingText(of: "t")
        canvas.updateTextEdit("See [[Lecture]] typed")
        var isSaved = false
        let autosave = Task { @MainActor in
            try await canvas.save()
            isSaved = true
        }
        for _ in 0..<50 where !isSaved { await Task.yield() }
        XCTAssertFalse(isSaved, "The save waits for the move.")

        presenter.letGo()
        try await move.value
        try await autosave.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertNil(canvas.errorMessage)
        XCTAssertFalse(canvas.hasUnsavedChanges)
        XCTAssertEqual(canvas.file.nodes.map(\.content), [.file(path: "Renamed.md", subpath: nil), .text("See [[Renamed]] typed")])
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Board.canvas")), canvas.file.data)
        canvas.endEditing()
        while canvas.undoManager.canUndo { canvas.undoManager.undo() }
        XCTAssertEqual(canvas.file.nodes.map(\.content), [.file(path: "Renamed.md", subpath: nil), .text("See [[Renamed]]"),
                                                          .text("Gone [[Renamed|that one]]")], "The card deleted before the move links to the new name.")
    }

    func testABaseKeepsItsViewAndItsUndoWhenItOrANoteEditedInItIsRenamed() async throws {
        let note = "---\nstatus: open\n---\n"
        let (workspace, vault) = try await makeWindowAndVault(files: [
            "Tasks.base": "views:\n  - type: table\n    name: First\n  - type: table\n    name: Second\n", "Folder/Task.md": note,
        ])
        let store = try XCTUnwrap(workspace.store), index = try XCTUnwrap(workspace.index)
        let modelCache = workspace.document(for: workspace.layout.activeTab.id).baseModelCache
        func model(ofBaseAt basePath: VaultPath) -> BaseDocumentModel {
            modelCache.model(for: EmbeddedBaseView.EmbedIdentity(source: .file(basePath), embeddingNote: basePath, viewName: nil)) {
                BaseDocumentModel(source: .file(basePath), contextPath: basePath, store: store, index: index)
            }
        }
        let base = model(ofBaseAt: try VaultPath("Tasks.base"))
        await base.reload()
        await base.selectView(named: "Second")
        let isEdited = await base.setProperty(.note("status"), of: try VaultPath("Folder/Task.md"), to: .text("done"))
        XCTAssertTrue(isEdited)

        await workspace.rename(try VaultPath("Folder/Task.md"), to: "Homework")
        await workspace.rename(try VaultPath("Folder"), to: "Work")
        await workspace.rename(try VaultPath("Tasks.base"), to: "Jobs")

        let renamedBase = model(ofBaseAt: try VaultPath("Jobs.base"))
        XCTAssertTrue(renamedBase === base, "The tab goes on with the base it showed.")
        XCTAssertEqual(renamedBase.selectedView?.name, "Second")
        let isUndone = await renamedBase.undoNewestEdit()
        XCTAssertTrue(isUndone, renamedBase.actionErrorMessage ?? "")
        XCTAssertEqual(try text(of: "Work/Homework.md", in: vault), note)
        await renamedBase.reload()
        XCTAssertNil(renamedBase.loadErrorMessage)
    }

    // MARK: Another vault opened during a move

    /// The question was asked in one vault and answered in another, where the same path names another file.
    func testAnAnswerGivenAfterAVaultSwitchMovesNothingInTheNewVault() async throws {
        let (workspace, firstVault) = try await makeWindowAndVault(files: ["Lecture.md": "first", "Linker.md": "[[Lecture]]"])
        let secondVault = try makeVault(files: ["Lecture.md": "second"])
        let outcome = await workspace.move(try VaultPath("Lecture.md"), to: try VaultPath("Renamed.md"))
        XCTAssertEqual(outcome, .awaitingAnswer)
        let pendingMove = try XCTUnwrap(workspace.linkUpdateQuestions.current)
        try await workspace.openFolderAsVault(secondVault)

        await workspace.resolve(pendingMove, updatesLinks: true)

        XCTAssertEqual(try text(of: "Lecture.md", in: secondVault), "second", "The file of the same name in the other vault stays.")
        XCTAssertFalse(exists("Renamed.md", in: secondVault))
        XCTAssertEqual(try text(of: "Lecture.md", in: firstVault), "first")
        XCTAssertFalse(exists("Renamed.md", in: firstVault))
        XCTAssertEqual(workspace.errorMessage, FileMoveRefusal.vaultClosed(movedName: "Lecture.md").message)
    }

    /// A move that ends after the switch has moved its own vault's file, and touches nothing of the vault open now.
    func testAMoveThatEndsAfterAVaultSwitchLeavesTheNewVaultsTabsAlone() async throws {
        let (workspace, firstVault) = try await makeWindowAndVault(files: ["Lecture.md": "first", "Other.md": ""])
        let secondVault = try makeVault(files: ["Lecture.md": "second", "Other.md": ""])
        let presenter = FileHoldingPresenter(holding: firstVault.appendingPathComponent("Lecture.md"))
        defer { presenter.letGo() }
        let move = Task { @MainActor in await workspace.rename(try VaultPath("Lecture.md"), to: "Renamed") }
        try await waitUntil("the move to reach the file") { presenter.isHoldingAWriter }
        try await workspace.openFolderAsVault(secondVault)
        let note = try await open("Lecture.md", in: workspace)
        note.text = "second typed"

        presenter.letGo()
        try await move.value

        XCTAssertTrue(exists("Renamed.md", in: firstVault), "Its own vault's file moved.")
        XCTAssertFalse(exists("Lecture.md", in: firstVault))
        XCTAssertEqual(note.path, try VaultPath("Lecture.md"), "The session of the same path here stays.")
        XCTAssertEqual(workspace.layout.activeTab.path, try VaultPath("Lecture.md"))
        XCTAssertEqual(workspace.tabDocuments[workspace.layout.activeTab.id]?.loadedPath, try VaultPath("Lecture.md"))
        XCTAssertFalse(exists("Renamed.md", in: secondVault))
        try await note.save()
        XCTAssertEqual(try text(of: "Lecture.md", in: secondVault), "second typed")
    }

    // MARK: Helpers

    private func makeVault(files: [String: String]) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "SlowMoveVault", for: self).root.resolvingSymlinksInPath()
        for (relativePath, contents) in files {
            let location = vault.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        return vault
    }

    private func makeWindowAndVault(files: [String: String]) async throws -> (WorkspaceModel, URL) {
        let vault = try makeVault(files: files)
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        try await waitUntil { window.indexScan.hasFinished }
        return (window, vault)
    }

    private func open(_ relativePath: String, in window: WorkspaceModel, placement: TabPlacement = .currentTab) async throws -> MarkdownSession {
        let path = try VaultPath(relativePath)
        await window.open(path, placement: placement)
        return try XCTUnwrap(window.openMarkdownSession(at: path))
    }

    private func text(of relativePath: String, in vault: URL) throws -> String {
        try String(contentsOf: vault.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func exists(_ relativePath: String, in vault: URL) -> Bool {
        FileManager.default.fileExists(atPath: vault.appendingPathComponent(relativePath).path)
    }
}
