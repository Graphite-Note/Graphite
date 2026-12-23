/**
 * File: UiWorkspaceModelFixTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Vault switching, link following, external changes, and attachment saving in the
 *
 * Authors: Félix Chevalier, Bahey Shalash
 * Version: 0.16
 * Date: 23/12/2026
 */

import XCTest
import Observation
import os
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// Vault switching, link following, external changes, and attachment saving in the
/// workspace model, run against real vault folders.
@MainActor
final class UiWorkspaceModelFixTests: XCTestCase {
    private var temporaryDirectories: [URL] = []
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        // The workspace remembers vaults, and keeps their indexes, in preferences and folders
        // of this test's own.
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    override func tearDown() async throws {
        for directory in temporaryDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    // MARK: Helpers

    private func makeVault(files: [String: String] = [:], folders: [String] = []) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "WorkspaceVault", for: self).root
        temporaryDirectories.append(vault)
        for folder in folders {
            try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder, isDirectory: true), withIntermediateDirectories: true)
        }
        for (path, contents) in files {
            let location = vault.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        // The workspace reads the folder through its resolved path, as the file system reports it.
        return vault.resolvingSymlinksInPath()
    }

    private func openedWorkspace(_ vault: URL) async throws -> WorkspaceModel {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        return workspace
    }

    private func fileText(_ path: String, in vault: URL) -> String? {
        (try? Data(contentsOf: vault.appendingPathComponent(path))).flatMap { data in String(data: data, encoding: .utf8) }
    }

    /// Suspends the calling task until it is cancelled, and from the cancellation itself starts `work` on
    /// the main actor. A task created there is enqueued on the main actor at once, so when the canceller
    /// is on the main actor, `work` runs before the canceller comes back to it from a wait elsewhere.
    /// The waiting task's own resumption gives no such order: it passes through the global executor.
    private func suspendUntilCancelled(thenStartOnMainActor work: @escaping @Sendable @MainActor () -> Void) async {
        let waiting = OSAllocatedUnfairLock<CheckedContinuation<Void, Never>?>(initialState: nil)
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Checked under the lock `onCancel` takes: a cancellation that came first is seen here,
                // and one that comes later finds the continuation.
                let isAlreadyCancelled = waiting.withLock { storedContinuation in
                    guard !Task.isCancelled else { return true }
                    storedContinuation = continuation
                    return false
                }
                if isAlreadyCancelled { continuation.resume() }
            }
        } onCancel: {
            Task { @MainActor in work() }
            let storedContinuation = waiting.withLock { storedContinuation in
                defer { storedContinuation = nil }
                return storedContinuation
            }
            storedContinuation?.resume()
        }
    }

    // MARK: Vault settings

    func testDeepLinkCreatingAUniqueNoteRefreshesTheSidebar() async throws {
        let vault = try makeVault(files: ["Idea.md": "existing idea"])
        let workspace = device.makeWorkspace()
        workspace.store = VaultStore(root: vault)
        await workspace.refreshDirectory()
        XCTAssertEqual(workspace.rootEntries.map(\.path.rawValue), ["Idea.md"])

        await workspace.handle(try XCTUnwrap(URL(string: "graphite://new?file=Idea&content=another%20idea&silent=true")))

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(fileText("Idea 1.md", in: vault), "another idea")
        XCTAssertEqual(Set(workspace.rootEntries.map(\.path.rawValue)), ["Idea.md", "Idea 1.md"])
    }

    /// A vault whose `app.json` cannot be read used to keep the previous vault's settings,
    /// including permanent deletion without confirmation.
    func testUnreadableSettingsFallBackToObsidianDefaultsAfterSwitchingVaults() async throws {
        let permanentDeletionVault = try makeVault(files: [".obsidian/app.json": #"{"trashOption":"none","promptDelete":false,"fileSortOrder":"alphabeticalReverse"}"#])
        let unreadableSettingsVault = try makeVault(files: [".obsidian/app.json": #"{"trashOption":"#])
        let workspace = try await openedWorkspace(permanentDeletionVault)
        XCTAssertEqual(workspace.vaultSettings.deletionMethod, .permanent)
        XCTAssertFalse(workspace.vaultSettings.confirmsDeletion)

        try await workspace.openFolderAsVault(unreadableSettingsVault)

        XCTAssertEqual(workspace.vaultSettings, ObsidianSettings())
        XCTAssertEqual(workspace.vaultSettings.deletionMethod, .systemTrash)
        XCTAssertTrue(workspace.vaultSettings.confirmsDeletion)
        XCTAssertNotNil(workspace.errorMessage)
    }

    // MARK: Leaving a vault

    /// Creating a vault that cannot be switched to used to leave its empty folder behind,
    /// so trying the same name again failed.
    func testCreatingVaultThatCannotBeOpenedLeavesNoFolder() async throws {
        let vault = try makeVault(files: ["Note.md": "original"])
        let parentFolder = try makeVault()
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        session.text = "edited while another app changed the note"
        session.hasExternalConflict = true

        do {
            try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))
            XCTFail("A note in conflict cannot be saved, so the vault switch is refused.")
        } catch {
            XCTAssertEqual(error as? GraphiteError, .conflict)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: parentFolder.appendingPathComponent("Fresh").path))
    }

    /// A vault created while another opens is skipped once a third is picked: its empty folder stayed, and held its name.
    func testAVaultCreatedButSkippedForAnotherPickedRightAfterLeavesNoFolder() async throws {
        let parentFolder = try makeVault()
        let slowVault = try makeVault(), pickedVault = try makeVault()
        let workspace = try await openedWorkspace(try makeVault())

        let opening = Task { @MainActor in try await workspace.openFolderAsVault(slowVault) }
        let creating = Task { @MainActor in try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder)) }
        let picking = Task { @MainActor in try await workspace.openFolderAsVault(pickedVault) }
        for switching in [opening, creating, picking] { try await switching.value }

        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, pickedVault.lastPathComponent)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parentFolder.path), [])
    }

    /// Text typed while the next vault is read is saved before the note closes.
    func testTextTypedWhileAnotherVaultOpensIsSaved() async throws {
        let firstVault = try makeVault(files: ["Note.md": "original"])
        let secondVault = try makeVault()
        let workspace = try await openedWorkspace(firstVault)
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)

        let switching = Task { @MainActor in try await workspace.openFolderAsVault(secondVault) }
        // Lets the switch pass its first save and start reading the new vault.
        await Task.yield()
        session.text = "original plus words typed while the vault opens"
        try await switching.value

        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, secondVault.lastPathComponent)
        XCTAssertEqual(fileText("Note.md", in: firstVault), "original plus words typed while the vault opens")
    }

    /// BUG-ARCH-03: The open drawing saves through the open vault's store and settings, so a switch, such
    /// as a `graphite://open?vault=` link, is refused while its editor is up.
    func testVaultSwitchIsRefusedWhileADrawingIsOpen() async throws {
        let firstVault = try makeVault(files: ["Note.md": "original"])
        let secondVault = try makeVault()
        let workspace = try await openedWorkspace(firstVault)
        let firstVaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        workspace.drawingEditorRequest = DrawingEditorRequest(
            target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
            title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil, background: .white, format: .png)

        do {
            try await workspace.openFolderAsVault(secondVault)
            XCTFail("A drawing is open, so the vault switch is refused.")
        } catch {
            XCTAssertEqual(error as? VaultSwitchRefusal, .drawingIsOpen)
        }
        XCTAssertEqual(workspace.currentVaultIdentifier, firstVaultIdentifier)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, firstVault.lastPathComponent)
        XCTAssertNotNil(workspace.drawingEditorRequest)
    }

    #if os(macOS)
    /// HUNT-879: Another vault opened in the window that Settings edits closed the sheet open there, with what was typed in it.
    func testVaultSwitchIsRefusedWhileASheetIsOpenInSettings() async throws {
        let firstVault = try makeVault(files: ["Note.md": "original"])
        let secondVault = try makeVault()
        let workspace = try await openedWorkspace(firstVault)
        let firstVaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let frontmostWindow = FrontmostWindow(processServices: device.makeServices())
        frontmostWindow.workspace = workspace
        frontmostWindow.settingsSheetChanged(isShown: true)

        do {
            try await workspace.openFolderAsVault(secondVault)
            XCTFail("The sheet belongs to the open vault, so the vault switch is refused.")
        } catch {
            XCTAssertEqual(error as? VaultSwitchRefusal, .settingsSheetIsOpen)
        }
        XCTAssertEqual(workspace.currentVaultIdentifier, firstVaultIdentifier)

        // HUNT-920: Settings, in front, held the reason back behind its sheet.
        var broughtToFrontCount = 0
        workspace.openWindow.bringToFront = { broughtToFrontCount += 1 }
        workspace.showVaultSwitchProblem("Not now.", after: VaultSwitchRefusal.settingsSheetIsOpen)
        XCTAssertEqual(broughtToFrontCount, 1)
        XCTAssertEqual(workspace.errorMessage, "Not now.")
        workspace.showVaultSwitchProblem("Not found.", after: VaultSwitchRefusal.drawingIsOpen)
        XCTAssertEqual(broughtToFrontCount, 1, "Only a sheet over Settings hides the reason.")
        workspace.errorMessage = nil

        frontmostWindow.settingsSheetChanged(isShown: false)
        try await workspace.openFolderAsVault(secondVault)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, secondVault.lastPathComponent, "Once it is closed the vault opens.")

        frontmostWindow.settingsSheetsOnlyShow = SettingsPage.general.sheetsOnlyShow
        frontmostWindow.settingsSheetChanged(isShown: true)
        try await workspace.openFolderAsVault(firstVault)
        XCTAssertEqual(workspace.currentVaultIdentifier, firstVaultIdentifier, "The Guide and the tour, over General, open vaults themselves.")
    }
    #endif

    /// HUNT-672: The same for a drawing begun while a slow vault, as one in iCloud, is still opening.
    func testVaultSwitchIsRefusedForADrawingBegunWhileTheVaultOpens() async throws {
        let firstVault = try makeVault(files: ["Note.md": "original"])
        let secondVault = try makeVault(files: ["Note.md": "another note"])
        let workspace = try await openedWorkspace(firstVault)
        let firstVaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)

        // Runs at once, up to its first wait: reaching the second vault's folder.
        let switching = Task.immediate { @MainActor in try await workspace.openFolderAsVault(secondVault) }
        workspace.drawingEditorRequest = DrawingEditorRequest(
            target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
            title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil, background: .white, format: .png)

        do {
            try await switching.value
            XCTFail("The drawing would be saved into the vault that opened.")
        } catch {
            XCTAssertEqual(error as? VaultSwitchRefusal, .drawingIsOpen)
        }
        XCTAssertEqual(workspace.currentVaultIdentifier, firstVaultIdentifier)
        XCTAssertNotNil(workspace.drawingEditorRequest)
    }

    /// The open vault's folder moved: the same vault opens again, and the drawing stays open.
    func testReopeningTheMovedVaultKeepsTheOpenDrawing() async throws {
        let vault = try makeVault(files: ["Note.md": "original"])
        let workspace = try await openedWorkspace(vault)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        workspace.drawingEditorRequest = DrawingEditorRequest(
            target: .newDrawing(notePath: try VaultPath("Note.md"), insertionRange: NSRange(location: 0, length: 0)),
            title: "New Drawing", initialStrokeData: Data(), canvasWidth: nil, background: .white, format: .png)

        await workspace.vaultFolderDidMove(to: vault)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.currentVaultIdentifier, vaultIdentifier)
        XCTAssertNotNil(workspace.drawingEditorRequest)
    }

    /// HUNT-615: A vault made in Graphite is found by its name inside the folder chosen for it, so a new name
    /// given in the Finder used to leave it unfindable, and opening it again made it a different vault.
    func testAVaultMadeInGraphiteStaysTheSameVaultWhenItsFolderIsRenamed() async throws {
        let parentFolder = try makeVault()
        let workspace = try await openedWorkspace(try makeVault())
        try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let renamedFolder = parentFolder.appendingPathComponent("Renamed", isDirectory: true)
        try FileManager.default.moveItem(at: parentFolder.appendingPathComponent("Fresh", isDirectory: true), to: renamedFolder)

        await workspace.vaultFolderDidMove(to: renamedFolder)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.currentVaultIdentifier, vaultIdentifier)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, "Renamed")
        let knownVault = try XCTUnwrap(workspace.vaultLibrary.list.vaults.first { knownVault in knownVault.id == vaultIdentifier })
        XCTAssertEqual(knownVault.location.relativePath, "Renamed", "The next launch finds the vault under its new name.")
    }

    /// A new vault took over the recovery copies, drafts and tabs of an older one whose folder had been there: old text of
    /// another vault was offered for its notes.
    func testAVaultMadeWhereAnOlderOneWasBeginsAnew() async throws {
        let parentFolder = try makeVault(), elsewhere = try makeVault(), away = try makeVault()
        let note = try VaultPath("Note.md")
        let workspace = try await openedWorkspace(away)
        try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))
        let olderIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let folder = parentFolder.appendingPathComponent("Fresh", isDirectory: true), movedFolder = elsewhere.appendingPathComponent("Fresh", isDirectory: true)
        try Data("older".utf8).write(to: folder.appendingPathComponent("Note.md"))
        await workspace.open(note)
        let applicationSupportFolder = device.applicationFolders.applicationSupportFolder
        let copiesOfTheOlder = try FileRecoveryStore.forVault(identifier: olderIdentifier, in: applicationSupportFolder)
        _ = try copiesOfTheOlder.takeSnapshot(of: "older still", for: note, minimumInterval: 0)
        try await workspace.openFolderAsVault(away)
        try FileManager.default.moveItem(at: folder, to: movedFolder)

        try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))

        let newerIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        XCTAssertNotEqual(newerIdentifier, olderIdentifier)
        XCTAssertNil(workspace.selection)
        XCTAssertEqual(try FileRecoveryStore.forVault(identifier: newerIdentifier, in: applicationSupportFolder).snapshots(for: note).count, 0)
        XCTAssertNil(workspace.vaultLibrary.vault(withIdentifier: olderIdentifier), "Its folder cannot be found by its name in the folder it was made in.")

        try await workspace.openFolderAsVault(movedFolder)
        XCTAssertEqual(workspace.currentVaultIdentifier, olderIdentifier, "The moved folder is the same vault.")
        XCTAssertEqual(workspace.selection, note)
        XCTAssertTrue(try copiesOfTheOlder.snapshots(for: note).contains { copy in try copiesOfTheOlder.text(of: copy) == "older still" })
        XCTAssertNotNil(workspace.vaultLibrary.vault(withIdentifier: newerIdentifier))
    }

    func testAnOlderVaultIsListedWhereItsFolderWentOnceANewOneTakesItsPlace() async throws {
        let parentFolder = try makeVault(files: ["Fresh/Note.md": "older"]), elsewhere = try makeVault()
        let folder = parentFolder.appendingPathComponent("Fresh", isDirectory: true)
        let workspace = try await openedWorkspace(folder)
        let olderIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        try await workspace.openFolderAsVault(try makeVault())
        try FileManager.default.moveItem(at: folder, to: elsewhere.appendingPathComponent("Older", isDirectory: true))

        try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))

        XCTAssertNotEqual(workspace.currentVaultIdentifier, olderIdentifier)
        let olderVault = try XCTUnwrap(workspace.vaultLibrary.vault(withIdentifier: olderIdentifier))
        XCTAssertEqual(olderVault.name, "Older")
        try await workspace.openVault(olderVault)
        XCTAssertEqual(workspace.currentVaultIdentifier, olderIdentifier)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, "Older")
    }

    /// The new vault thrown away and the older one's folder renamed back: the list's entry of the new one leads to that folder.
    func testAnOlderVaultRenamedBackToTheNewOnesPlaceOpensAsItself() async throws {
        let parentFolder = try makeVault(files: ["Fresh/Note.md": "older"])
        let folder = parentFolder.appendingPathComponent("Fresh", isDirectory: true), movedFolder = parentFolder.appendingPathComponent("Older", isDirectory: true)
        let away = try makeVault()
        let workspace = try await openedWorkspace(folder)
        let olderIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        await workspace.open(try VaultPath("Note.md"))
        try await workspace.openFolderAsVault(away)
        try FileManager.default.moveItem(at: folder, to: movedFolder)
        try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))
        let newerIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        try await workspace.openFolderAsVault(away)
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: movedFolder, to: folder)

        try await workspace.openVault(try XCTUnwrap(workspace.vaultLibrary.vault(withIdentifier: newerIdentifier)))

        XCTAssertEqual(workspace.currentVaultIdentifier, olderIdentifier)
        XCTAssertEqual(workspace.selection, try VaultPath("Note.md"))
        XCTAssertNil(workspace.vaultLibrary.vault(withIdentifier: newerIdentifier), "One place never has two vaults.")
    }

    /// A folder put back from a backup, or by a sync, keeps what Graphite has for the vault: only a new vault begins anew.
    func testAFolderPutAtAVaultsPlaceByHandIsStillThatVault() async throws {
        let parentFolder = try makeVault(files: ["Fresh/Note.md": "older"])
        let folder = parentFolder.appendingPathComponent("Fresh", isDirectory: true)
        let workspace = try await openedWorkspace(folder)
        let identifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        try await workspace.openFolderAsVault(try makeVault())
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)

        try await workspace.openFolderAsVault(folder)

        XCTAssertEqual(workspace.currentVaultIdentifier, identifier)
    }

    /// Text typed just before the vault's folder was renamed had no file to be saved in: the vault was not opened at
    /// its new place, and Open Folder as Vault was refused too for as long as that text was there.
    func testTextTypedAsTheVaultsFolderIsRenamedGoesOnAtTheNewPlace() async throws {
        let parentFolder = try makeVault()
        let workspace = try await openedWorkspace(try makeVault())
        try await workspace.createVault(named: "Fresh", in: .pickedFolder(parentFolder))
        let folder = parentFolder.appendingPathComponent("Fresh", isDirectory: true)
        try Data("original".utf8).write(to: folder.appendingPathComponent("Note.md"))
        await workspace.open(try VaultPath("Note.md"))
        try XCTUnwrap(workspace.markdownSession).text = "original and typed"
        let renamedFolder = parentFolder.appendingPathComponent("Renamed", isDirectory: true)
        try FileManager.default.moveItem(at: folder, to: renamedFolder)

        await workspace.vaultFolderDidMove(to: renamedFolder)

        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, "Renamed")
        // macOS may report the rename as well, meanwhile, which opens the vault once more: the note is looked for anew each time.
        try await waitUntil("the typed text is in the file at the new place") {
            if workspace.markdownSession == nil { await workspace.open(try VaultPath("Note.md")) }
            try? await workspace.markdownSession?.save() // Refused as the vault opens once more: tried again.
            return fileText("Note.md", in: renamedFolder) == "original and typed"
        }
        XCTAssertEqual(workspace.markdownSession?.hasExternalConflict ?? false, false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path), "Nothing is made at the old place.")
    }

    /// A vault on a disk that was pulled out keeps no window: what could not be saved waits in a draft for its return.
    func testAVaultWhoseFolderIsGoneCanBeLeftWithTextNotSaved() async throws {
        let firstVault = try makeVault(files: ["Note.md": "original"])
        let secondVault = try makeVault()
        let workspace = try await openedWorkspace(firstVault)
        await workspace.open(try VaultPath("Note.md"))
        try XCTUnwrap(workspace.markdownSession).text = "original and typed"
        try FileManager.default.removeItem(at: firstVault)

        try await workspace.openFolderAsVault(secondVault)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, secondVault.lastPathComponent)

        try FileManager.default.createDirectory(at: firstVault, withIntermediateDirectories: true)
        try Data("original".utf8).write(to: firstVault.appendingPathComponent("Note.md"))
        try await workspace.openFolderAsVault(firstVault)
        await workspace.open(try VaultPath("Note.md"))
        XCTAssertEqual(workspace.markdownSession?.text, "original and typed")
    }

    /// BUG-ARCH-04: Text typed while the vault being left unloads its plugins, whose last save then fails,
    /// is never let go with its session: the switch is refused and the text stays open.
    func testFailedLastSaveOfAVaultSwitchKeepsTheVaultAndTheTypedText() async throws {
        let firstVault = try makeVault(files: ["Note.md": "original"])
        let secondVault = try makeVault()
        let workspace = try await openedWorkspace(firstVault)
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let firstVaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        // A font size changed just before. Once its checked saves are done, the switch cancels this
        // waiting save on the main actor, then writes the appearance and unloads the plugins before its
        // last save. The text is typed, and another app changes the note, from that cancellation: before
        // the switch comes back from those waits, however busy the machine.
        workspace.pendingAppearanceSave = Task.immediate { @MainActor in
            await self.suspendUntilCancelled {
                session.text = "original plus words typed while the plugins unload"
                session.hasExternalConflict = true
            }
        }

        do {
            try await workspace.openFolderAsVault(secondVault)
            XCTFail("The last save failed, so the vault switch is refused.")
        } catch {
            XCTAssertEqual(error as? GraphiteError, .conflict)
        }
        XCTAssertEqual(workspace.currentVaultIdentifier, firstVaultIdentifier)
        XCTAssertEqual(workspace.folderAccess?.root.lastPathComponent, firstVault.lastPathComponent)
        XCTAssertTrue(workspace.markdownSession === session)
        XCTAssertEqual(session.text, "original plus words typed while the plugins unload")
        XCTAssertEqual(fileText("Note.md", in: firstVault), "original")
    }

    /// HUNT-814: A size chosen while the vault's appearance file was read again (as after each save) went back to the
    /// file's, and was not written.
    func testATextSizeChosenWhileTheAppearanceFileIsReadStays() async throws {
        let vault = try makeVault(files: [".obsidian/appearance.json": #"{"baseFontSize": 16}"#])
        let workspace = try await openedWorkspace(vault)
        XCTAssertEqual(workspace.noteBaseFontSize, 16)
        try Data(##"{"baseFontSize": 16, "accentColor": "#ff0000"}"##.utf8)
            .write(to: vault.appendingPathComponent(".obsidian/appearance.json"))

        // Runs up to its wait for the file at once, so the size is chosen while the file is read.
        let reading = Task.immediate { @MainActor in await workspace.reloadVaultAppearance() }
        workspace.setNoteBaseFontSize(20)
        await reading.value

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.noteBaseFontSize, 20)
        XCTAssertEqual(workspace.vaultAppearance.accentHex?.lowercased(), "#ff0000")
        let written = try XCTUnwrap(fileText(".obsidian/appearance.json", in: vault))
        XCTAssertTrue(written.contains("20"), written)
        XCTAssertTrue(written.contains("#ff0000"), "The other app's change stays: \(written)")
    }

    /// BUG-ARCH-V01: The listening queue names files of the vault it was filled in; the next vault starts
    /// with none, so reading to the end there opens no note of the same path.
    func testVaultSwitchEmptiesTheListeningQueueAndThePenMarks() async throws {
        let firstVault = try makeVault(files: ["Reading.md": "Words read aloud.", "Week 3.md": "Queued in the first vault."])
        let secondVault = try makeVault(files: ["Week 3.md": "Another note at the same path."])
        let workspace = try await openedWorkspace(firstVault)
        workspace.setCorePluginEnabled(.readAloud, true)
        let reader = try XCTUnwrap(workspace.readAloud)
        let navigator = try XCTUnwrap(workspace.readAloudNavigator)
        // While something is read, a queued file waits for it to end.
        reader.readMarkdown("Words read aloud.", path: try VaultPath("Reading.md"), startsPlaying: false)
        XCTAssertTrue(reader.isActive)
        navigator.addToQueue(try VaultPath("Week 3.md"))
        _ = navigator.penTapped(ReadAloudNavigator.PenMark(sourceIdentifier: "Reading.md", pageIndex: 0,
                                                            range: NSRange(location: 0, length: 5), bounds: .zero))
        XCTAssertEqual(navigator.queue.map(\.path.rawValue), ["Week 3.md"])
        XCTAssertNotNil(navigator.penStart)

        try await workspace.openFolderAsVault(secondVault)

        XCTAssertTrue(navigator.queue.isEmpty)
        XCTAssertFalse(navigator.canGoToPreviousItem)
        XCTAssertNil(navigator.penStart)
        XCTAssertNil(navigator.penEnd)
    }

    /// BUG-ARCH-V02: Callout folds are kept per note path for the session; a note at the same path in the
    /// next vault starts from its own markers.
    func testVaultSwitchForgetsCalloutFolds() async throws {
        let firstVault = try makeVault(files: ["Lecture.md": "> [!NOTE]- Title\n> body\n"])
        let secondVault = try makeVault(files: ["Lecture.md": "> [!NOTE]- Title\n> another body\n"])
        let workspace = try await openedWorkspace(firstVault)
        let key = ReadAloudFolding.calloutKey(type: "note", title: "Title")
        workspace.calloutFolds.setExpanded(true, notePath: "Lecture.md", key: key)

        try await workspace.openFolderAsVault(secondVault)

        XCTAssertEqual(workspace.calloutFolds.expansion(for: "Lecture.md"), [:])
        XCTAssertFalse(workspace.calloutFolds.isExpanded(notePath: "Lecture.md", key: key, initially: false))
    }

    /// BUG-CANVAS-06: A graph query of the vault being left that ends after the switch neither fills the
    /// cache nor reaches the next vault's graph.
    func testAGraphQueryOfTheVaultBeingLeftIsNotShownInTheNextVault() async throws {
        let firstVault = try makeVault(files: ["Old.md": "A note of the vault being left."])
        let workspace = try await openedWorkspace(firstVault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let nextIndex = try VaultIndex(databaseURL: try makeVault().appendingPathComponent("index.sqlite"))

        // The query runs at once, on the main actor, up to its read of the old vault's index. It can
        // resume only when this test next waits, so the switch below happens while the read is in flight
        // however busy the machine is. (A yield gives no such order: its continuation goes through the
        // global executor, and the read could finish and be kept before the switch.)
        let staleQuery = Task.immediate { @MainActor in await workspace.vaultGraph() }
        // What the switch's reset does while the old vault's query runs.
        workspace.index = nextIndex
        workspace.graphCache = nil
        let staleGraph = await staleQuery.value
        let currentGraph = await workspace.vaultGraph()

        XCTAssertNil(staleGraph)
        let currentNodes = try XCTUnwrap(currentGraph).nodes.map(\.id)
        XCTAssertFalse(currentNodes.contains("Old.md"), "\(currentNodes)")
    }

    /// A window that changes vaults reads the next vault's graph and map, even when the two vaults' structure
    /// versions are the same number: the views read them again on `vaultStructureKey`, and a window opened before
    /// its index reads them once the index is there. (Seen 2026-11-27: the Large vault's window drew the
    /// Release vault's graph, and a graph tab restored at launch stayed on "Reading links…".)
    func testTheVaultStructureKeyChangesWithTheVaultAndItsIndexNotOnlyWithTheStructureVersion() async throws {
        let firstVault = try makeVault(files: ["Old.md": "A note of the first vault."])
        let secondVault = try makeVault(files: ["New.md": "A note of the second vault."])
        let workspace = try await openedWorkspace(firstVault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let firstKey = workspace.vaultStructureKey
        XCTAssertNotNil(firstKey.index, "The key names the vault's index once it is open.")

        try await workspace.openFolderAsVault(secondVault)
        try await waitUntil { workspace.hasCompletedIndexScan && workspace.index != nil }
        let secondKey = workspace.vaultStructureKey
        XCTAssertNotEqual(firstKey.vaultIdentifier, secondKey.vaultIdentifier)
        XCTAssertNotEqual(firstKey, VaultStructureKey(vaultIdentifier: secondKey.vaultIdentifier, index: secondKey.index,
                                                      structureVersion: firstKey.structureVersion),
                          "With the same structure version, another vault is another key.")
        let graph = await workspace.vaultGraph()
        let nodes = try XCTUnwrap(graph).nodes.map(\.id)
        XCTAssertTrue(nodes.contains("New.md"), "\(nodes)")
        XCTAssertFalse(nodes.contains("Old.md"), "\(nodes)")
    }

    /// HUNT-384: a graph read from the index of the vault being left, which stays until the next vault's is open, is
    /// not the next vault's graph, even under the same structure version.
    func testAGraphKeptFromTheIndexOfTheVaultBeingLeftIsNotTheNextVaultsGraph() async throws {
        let firstVault = try makeVault(files: ["Old.md": "A note of the vault being left."])
        let workspace = try await openedWorkspace(firstVault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let oldGraph = await workspace.vaultGraph()
        XCTAssertTrue(try XCTUnwrap(oldGraph).nodes.contains { node in node.id == "Old.md" })

        // The next vault's index comes in, the structure version as it was.
        workspace.index = try VaultIndex(databaseURL: try makeVault().appendingPathComponent("index.sqlite"))
        let nextGraph = await workspace.vaultGraph()
        let nextNodes = try XCTUnwrap(nextGraph).nodes.map(\.id)
        XCTAssertFalse(nextNodes.contains("Old.md"), "\(nextNodes)")
    }

    /// The tags kept for suggestions from the index of the vault being left are not the next vault's, even under the same
    /// index version: the kept tags name the index they were read from (as the graph does, HUNT-384).
    func testTagSuggestionsKeptFromTheIndexOfTheVaultBeingLeftAreNotTheNextVaults() async throws {
        let firstVault = try makeVault(files: ["Old.md": "A note of the vault being left. #oldvaulttag"])
        let workspace = try await openedWorkspace(firstVault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let suggestions = workspace.propertySuggestions
        let oldTags = await suggestions.vaultTags("oldvault", 10).map(\.tag)
        XCTAssertEqual(oldTags, ["oldvaulttag"])

        // The next vault's index comes in, the index version as it was.
        workspace.index = try VaultIndex(databaseURL: try makeVault().appendingPathComponent("index.sqlite"))
        let nextTags = await suggestions.vaultTags("oldvault", 10).map(\.tag)
        XCTAssertEqual(nextTags, [], "The next vault suggests none of the tags of the vault it left.")
    }

    /// A map query of the vault being left that ends after the switch neither fills the cache
    /// nor reaches the next vault's map.
    func testAMapQueryOfTheVaultBeingLeftIsNotShownInTheNextVault() async throws {
        let firstVault = try makeVault(files: ["Paris.md": "---\ncoordinates: [48.8566, 2.3522]\n---\n# Paris\n"])
        let workspace = try await openedWorkspace(firstVault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let nextIndex = try VaultIndex(databaseURL: try makeVault().appendingPathComponent("index.sqlite"))

        let staleQuery = Task { @MainActor in await workspace.placedNotes() }
        await Task.yield()
        // What the switch's reset does while the old vault's query runs.
        workspace.index = nextIndex
        workspace.placedNotesCache = nil
        let staleNotes = await staleQuery.value
        let currentNotes = await workspace.placedNotes()

        XCTAssertNil(staleNotes)
        XCTAssertEqual(try XCTUnwrap(currentNotes).map(\.path.rawValue), [])
    }

    /// The folds, recent files, and tabs remembered for a vault go with it from the list.
    func testRemovingVaultFromListForgetsItsRememberedState() async throws {
        let removedVault = try makeVault(files: ["Private note.md": "secret"])
        let otherVault = try makeVault()
        let workspace = try await openedWorkspace(removedVault)
        await workspace.open(try VaultPath("Private note.md"))
        let removedIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        let rememberedKeys = ["GraphiteRecentFiles.", "GraphiteExpandedFolders.", "GraphiteTabLayout."].map { prefix in prefix + removedIdentifier.uuidString }
        device.defaults.set(["Folder"], forKey: rememberedKeys[1])
        XCTAssertNotNil(device.defaults.object(forKey: rememberedKeys[0]))
        XCTAssertNotNil(device.defaults.object(forKey: rememberedKeys[2]))

        try await workspace.openFolderAsVault(otherVault)
        try workspace.removeFromVaultList(try XCTUnwrap(workspace.vaultLibrary.vault(withIdentifier: removedIdentifier)))

        XCTAssertNil(workspace.vaultLibrary.vault(withIdentifier: removedIdentifier))
        for key in rememberedKeys { XCTAssertNil(device.defaults.object(forKey: key), key) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: removedVault.appendingPathComponent("Private note.md").path))
    }

    // MARK: Links

    /// A dot that starts no known file type is part of the note's name, as in Obsidian.
    func testFollowingMissingLinkWithDotInNameCreatesNote() async throws {
        let vault = try makeVault(files: ["Source.md": "[[Homework 2.1]]"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let source = try VaultPath("Source.md")

        await workspace.follow("Homework 2.1", from: source)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.selection, try VaultPath("Homework 2.1.md"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Homework 2.1.md").path))
    }

    /// `[[./New]]` and `[[../Other/New]]` are read from the note's own folder, so the note is made where the link then finds it.
    func testFollowingAMissingLinkWrittenFromTheNotesFolderMakesTheNoteWhereTheLinkFindsIt() async throws {
        let vault = try makeVault(files: ["Course/Source.md": "[[./Summary]] [[../Labs/Lab 1]]"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let source = try VaultPath("Course/Source.md")

        for (link, note) in [("./Summary", "Course/Summary.md"), ("../Labs/Lab 1", "Labs/Lab 1.md")] {
            await workspace.follow(link, from: source)
            XCTAssertNil(workspace.errorMessage, link)
            XCTAssertEqual(workspace.selection, try VaultPath(note))
            let found = await workspace.resolveLink(link, from: source)
            XCTAssertEqual(found, try VaultPath(note), "The link finds the note it made.")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Summary.md").path))
    }

    /// HUNT-159: a link to a name several files share opens the closest one, as in Obsidian, with no search left in a
    /// sidebar the person may not see and no notice pointing at it.
    func testFollowingALinkToASharedNameOpensTheClosestWithNoSearchOrNotice() async throws {
        let vault = try makeVault(files: ["Course/Source.md": "[[Summary]]", "Course/Summary.md": "near\n", "Other/Far/Summary.md": "far\n"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let searchFocusRequests = workspace.searchFocusRequest, searchRevealRequests = workspace.searchResultsRevealRequest

        await workspace.follow("Summary", from: try VaultPath("Course/Source.md"))

        XCTAssertEqual(workspace.selection, try VaultPath("Course/Summary.md"))
        XCTAssertEqual(workspace.searchQuery, "")
        XCTAssertNil(workspace.notice)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.searchFocusRequest, searchFocusRequests)
        XCTAssertEqual(workspace.searchResultsRevealRequest, searchRevealRequests)
    }

    /// A missing attachment is not created as a note.
    func testFollowingMissingAttachmentLinkCreatesNothing() async throws {
        let vault = try makeVault(files: ["Source.md": "![[Diagram.png]]"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }

        await workspace.follow("Diagram.png", from: try VaultPath("Source.md"))

        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Diagram.png.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Diagram.png").path))
    }

    /// BUG-ARCH-01: a missing recording or video is an attachment too, so no media kind becomes a note.
    func testFollowingMissingMediaLinkCreatesNothing() async throws {
        let mediaFileNames = ["Lecture.flac", "Lecture.ogg", "Lecture.3gp", "Clip.webm", "Clip.m4v"]
        let vault = try makeVault(files: ["Source.md": mediaFileNames.map { fileName in "![[\(fileName)]]" }.joined(separator: "\n")])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let source = try VaultPath("Source.md")

        for mediaFileName in mediaFileNames {
            workspace.errorMessage = nil
            await workspace.follow(mediaFileName, from: source)

            XCTAssertNotNil(workspace.errorMessage, mediaFileName)
            XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent(mediaFileName + ".md").path), mediaFileName)
        }
    }

    /// `[[Projects]]` beside a Projects folder names a note, not the folder.
    func testFollowingLinkNamedLikeFolderCreatesNoteInsteadOfOpeningFolder() async throws {
        let vault = try makeVault(files: ["Source.md": "[[Projects]]", "Projects/Plan.md": "plan"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan }
        let source = try VaultPath("Source.md")

        let resolvedBeforeCreation = await workspace.resolveLink("Projects", from: source)
        XCTAssertNil(resolvedBeforeCreation)
        await workspace.follow("Projects", from: source)

        XCTAssertEqual(workspace.selection, try VaultPath("Projects.md"))
        XCTAssertFalse(workspace.recentFiles.paths.contains(try VaultPath("Projects")))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Projects.md").path))
    }

    // MARK: Index scans

    /// A scan asked for while one runs, as a folder arriving from sync asks, used to be
    /// dropped; it now runs after the current scan.
    func testScanRequestedDuringScanRunsAfterIt() async throws {
        var notes: [String: String] = [:]
        for noteNumber in 1...200 { notes["Notes/Note \(noteNumber).md"] = "Note \(noteNumber) links [[Note \(noteNumber + 1)]]" }
        let vault = try makeVault(files: notes)
        let workspace = try await openedWorkspace(vault)
        let indexVersionBeforeScans = workspace.indexVersion
        let index = try XCTUnwrap(workspace.index)

        // The scan of opening may be over on a fast machine. Nothing is awaited between these two
        // requests, so the second one always arrives while the first is under way.
        workspace.startIndexing()
        XCTAssertTrue(workspace.isIndexing)
        workspace.startIndexing()
        // Written after the running scan may have passed it: only the scan that follows finds it.
        try Data("late".utf8).write(to: vault.appendingPathComponent("Notes/Note 0.md"))
        try await waitUntil { !workspace.isIndexing }

        let indexedFileCount = try await index.fileCount()
        XCTAssertEqual(indexedFileCount, 201)
        XCTAssertGreaterThanOrEqual(workspace.indexVersion - indexVersionBeforeScans, 1)
        XCTAssertTrue(workspace.hasCompletedIndexScan)
    }

    // MARK: External changes

    func testExternalChangesToHiddenFilesRefreshNothing() throws {
        let vault = try makeVault(files: [".obsidian/workspace.json": "{}", ".obsidian/app.json": "{}"])
        let changes: Set<URL> = [vault.appendingPathComponent(".obsidian/workspace.json"), vault.appendingPathComponent(".obsidian/app.json"), vault]
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: changes, root: vault, maximumFileCount: 200), .nothingShown)
    }

    func testVaultFolderReportedWithChangedFilesRefreshesOnlyThoseFiles() throws {
        let vault = try makeVault(files: ["Note.md": "text", "Drawing.png": "image", ".obsidian/workspace.json": "{}"])
        let changes: Set<URL> = [vault, vault.appendingPathComponent("Note.md"), vault.appendingPathComponent("Drawing.png"), vault.appendingPathComponent(".obsidian/workspace.json")]
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: changes, root: vault, maximumFileCount: 200),
                       .items(files: [try VaultPath("Drawing.png"), try VaultPath("Note.md")], folders: []))
    }

    /// A vault opened from its bookmark has the path `/private/…`, which the system drops from the path of an item that is
    /// there and keeps for one that is gone. A deletion then scanned the whole vault, and a file moved by another app was
    /// not followed (HUNT-872).
    func testTheOldPlaceOfAFileThatIsGoneIsStillInTheVault() async throws {
        let folder = try TemporaryVault.make(prefix: "GoneFiles", files: ["Kept.md": ""], for: self).root
        var isStale = false
        let vault = try URL(resolvingBookmarkData: folder.bookmarkData(), bookmarkDataIsStale: &isStale)
        let gone = try VaultPath("Course/Gone.md"), goneLocation = vault.appendingPathComponent(gone.rawValue)
        XCTAssertEqual(WorkspaceModel.vaultPath(for: goneLocation, root: vault), gone)
        XCTAssertEqual(WorkspaceModel.vaultPath(for: goneLocation, root: folder), gone)
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: [goneLocation], root: vault, maximumFileCount: 200), .items(files: [gone], folders: []))

        let link = folder.appendingPathExtension("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        defer { try? FileManager.default.removeItem(at: link) } // Left behind in the temporary folder at worst.
        XCTAssertEqual(WorkspaceModel.vaultPath(for: link.appendingPathComponent(gone.rawValue), root: link), gone)
        XCTAssertNil(WorkspaceModel.vaultPath(for: folder.deletingLastPathComponent().appendingPathComponent("Gone.md"), root: vault))
    }

    func testChangesThatCannotBeNamedFileByFileScanTheWholeVault() throws {
        let vault = try makeVault(files: ["Folder/Note.md": "text", "Other.md": "text"])
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: [vault], root: vault, maximumFileCount: 200), .wholeVault)
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: [], root: vault, maximumFileCount: 200), .wholeVault)
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: [vault.appendingPathComponent("Folder")], root: vault, maximumFileCount: 200),
                       .items(files: [], folders: [try VaultPath("Folder")]), "A folder reported is read on its own, not the whole vault.")
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: [URL(fileURLWithPath: "/elsewhere/Note.md")], root: vault, maximumFileCount: 200), .wholeVault)
        let manyChanges: Set<URL> = [vault.appendingPathComponent("Folder/Note.md"), vault.appendingPathComponent("Other.md")]
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: manyChanges, root: vault, maximumFileCount: 1), .wholeVault)
    }

    // MARK: PDFs changed by another app

    private func writePDF(pageCount: Int, to location: URL) throws {
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: pageCount).write(to: location)
    }

    /// Reopening a PDF another app changed keeps the reader on the page they were reading.
    func testReloadedPDFStaysOnCurrentPage() async throws {
        let vault = try makeVault()
        try writePDF(pageCount: 5, to: vault.appendingPathComponent("Lecture.pdf"))
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("Lecture.pdf"))
        let originalSession = try XCTUnwrap(workspace.pdfSession)
        originalSession.currentPageIndex = 3

        try writePDF(pageCount: 6, to: vault.appendingPathComponent("Lecture.pdf"))
        await workspace.checkOpenDocumentsForExternalChanges()

        let reloadedSession = try XCTUnwrap(workspace.pdfSession)
        XCTAssertFalse(reloadedSession === originalSession)
        XCTAssertEqual(reloadedSession.pageCount, 6)
        XCTAssertEqual(reloadedSession.currentPageIndex, 3)
    }

    /// Edits made to the PDF on screen while the other app's new version is read used to be dropped
    /// with the old session. They are kept, as a conflict with the other app's version. The edit is
    /// made by the function that reads the new version, so it is made exactly then, however fast the read is.
    func testEditsMadeWhileChangedPDFReloadsAreKept() async throws {
        let vault = try makeVault()
        let location = vault.appendingPathComponent("Lecture.pdf")
        try writePDF(pageCount: 2, to: location)
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("Lecture.pdf"))
        let originalSession = try XCTUnwrap(workspace.pdfSession)

        try writePDF(pageCount: 3, to: location)
        var didReadNewVersion = false
        await workspace.checkOpenDocumentsForExternalChanges { changedLocation, password in
            try originalSession.apply(.rotate(page: 0, clockwise: true))
            didReadNewVersion = true
            return try await workspace.openPDFSession(at: changedLocation, password: password)
        }

        XCTAssertTrue(didReadNewVersion, "The new version was read.")
        XCTAssertTrue(workspace.pdfSession === originalSession, "The session with the edit stays in its tab.")
        XCTAssertEqual(originalSession.pageCount, 2)
        XCTAssertTrue(originalSession.hasUnsavedChanges)
        XCTAssertTrue(originalSession.hasExternalConflict)
    }

    /// An edit made before the check finds the file changed is a conflict too, and nothing is reloaded.
    /// It is made after the check is started and before it runs, so it is always before the check ends.
    func testEditsMadeWhileTheChangeIsBeingFoundAreKept() async throws {
        let vault = try makeVault()
        let location = vault.appendingPathComponent("Lecture.pdf")
        try writePDF(pageCount: 2, to: location)
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("Lecture.pdf"))
        let originalSession = try XCTUnwrap(workspace.pdfSession)

        try writePDF(pageCount: 3, to: location)
        let check = Task { @MainActor in await workspace.checkOpenDocumentsForExternalChanges() }
        try originalSession.apply(.rotate(page: 0, clockwise: true))
        await check.value

        XCTAssertTrue(workspace.pdfSession === originalSession)
        XCTAssertEqual(originalSession.pageCount, 2)
        XCTAssertTrue(originalSession.hasUnsavedChanges)
        XCTAssertTrue(originalSession.hasExternalConflict)
    }

    // MARK: Attachments

    /// Images dropped in the same second get the same "Pasted image" name, and each drop
    /// saves in its own task. Each gets its own file and embed. (On the iPad two drops could
    /// both find the name free, and the second failed with the external-change error; this
    /// test's scheduling on macOS does not reproduce that interleaving by itself.)
    func testAttachmentsSavedTogetherUnderOneNameAreBothKept() async throws {
        let vault = try makeVault(files: ["Note.md": ""])
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let stem = WorkspaceModel.pastedImageStem(at: Date(timeIntervalSince1970: 1_800_000_000))

        let saves = (1...3).map { imageNumber in
            Task { @MainActor in await workspace.saveAttachment(Data("image \(imageNumber)".utf8), stem: stem, fileExtension: "png", into: session) }
        }
        for save in saves {
            let isSaved = await save.value
            XCTAssertTrue(isSaved, "Each save reports that it saved.")
        }

        XCTAssertNil(workspace.errorMessage)
        let attachmentNames = try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasPrefix(stem) }.sorted()
        // Numbered as Obsidian numbers new files: "Name.png", then "Name 1.png", "Name 2.png".
        XCTAssertEqual(attachmentNames, [stem + " 1.png", stem + " 2.png", stem + ".png"])
        for name in attachmentNames { XCTAssertTrue(session.text.contains(name), name) }
    }

    // MARK: Inserting into a note that changed

    func testRangeFollowsTextTypedBeforeIt() {
        let original = "Keep this: REPLACE ME"
        let range = (original as NSString).range(of: "REPLACE ME")
        let current = "IMPORTANT " + original
        XCTAssertEqual(WorkspaceModel.insertionRange(range, chosenIn: original, currentText: current), (current as NSString).range(of: "REPLACE ME"))
    }

    func testRangeStaysWhenTextIsTypedAfterIt() {
        let original = "Title\n\nREPLACE ME\n"
        let range = (original as NSString).range(of: "REPLACE ME")
        XCTAssertEqual(WorkspaceModel.insertionRange(range, chosenIn: original, currentText: original + "More text 🎉\n"), range)
    }

    func testRangeWhoseTextChangedIsNotReused() {
        let original = "Keep this: REPLACE ME, and this"
        let range = (original as NSString).range(of: "REPLACE ME")
        XCTAssertNil(WorkspaceModel.insertionRange(range, chosenIn: original, currentText: "Keep this: REPLACED, and this"))
        XCTAssertNil(WorkspaceModel.insertionRange(range, chosenIn: original, currentText: "Now keep this: REPLACE ME, and this too"))
    }

    /// A pasted image used to replace the characters at the selection's old place, which
    /// were the person's own text once they had typed before it while the image saved.
    func testTextTypedWhileAttachmentSavesIsKept() async throws {
        let vault = try makeVault(files: ["Note.md": "Keep this: REPLACE ME"])
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let textWhenPasted = session.text
        let selectionWhenPasted = (textWhenPasted as NSString).range(of: "REPLACE ME")
        session.text = "IMPORTANT " + textWhenPasted

        await workspace.saveAttachment(Data("image".utf8), stem: "Screenshot", fileExtension: "png", into: session, at: selectionWhenPasted, textWhenChosen: textWhenPasted)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(session.text.hasPrefix("IMPORTANT Keep this: "), session.text)
        XCTAssertTrue(session.text.contains("![[Screenshot.png]]"), session.text)
        XCTAssertFalse(session.text.contains("REPLACE ME"), session.text)
    }

    /// An attachment finished after its note closed used to lose its embed without a word.
    func testAttachmentSavedAfterItsNoteClosedIsReported() async throws {
        let vault = try makeVault(files: ["A.md": "first", "B.md": "second"])
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("A.md"))
        let closedSession = try XCTUnwrap(workspace.markdownSession)
        await workspace.open(try VaultPath("B.md"))
        XCTAssertNil(workspace.openMarkdownSession(at: try VaultPath("A.md")))

        await workspace.saveAttachment(Data("image".utf8), stem: "Photo", fileExtension: "png", into: closedSession)

        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Photo.png").path))
        XCTAssertEqual(fileText("A.md", in: vault), "first")
        let message = try XCTUnwrap(workspace.errorMessage)
        XCTAssertTrue(message.contains("Photo.png"), message)
    }

    // MARK: Links to dropped vault files

    /// A dropped file whose name another file shares, and which the index does not know
    /// yet, used to get a shortest link that named the other file.
    func testDroppedFileNotYetIndexedGetsFullPathWhenItsNameIsShared() async throws {
        let vault = try makeVault(files: ["Note.md": "", "Archive/Plan.md": "old plan"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan && !workspace.isIndexing }
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Notes"), withIntermediateDirectories: true)
        try Data("new plan".utf8).write(to: vault.appendingPathComponent("Notes/Plan.md"))

        let linkText = await workspace.linkText(for: try VaultPath("Notes/Plan.md"), in: try VaultPath("Note.md"))

        XCTAssertEqual(linkText, "[[Notes/Plan]]")
    }

    /// `![[Fig [1].png]]` is not a link, and `![[C#.pdf]]` names a heading of `C`.
    func testDroppedFileWithWikilinkReservedCharactersGetsMarkdownLink() async throws {
        let vault = try makeVault(files: ["Note.md": "", "Fig [1].png": "image", "C#.pdf": "document"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan && !workspace.isIndexing }

        let figureLink = await workspace.linkText(for: try VaultPath("Fig [1].png"), in: try VaultPath("Note.md"))
        let documentLink = await workspace.linkText(for: try VaultPath("C#.pdf"), in: try VaultPath("Note.md"))

        XCTAssertEqual(figureLink, #"![Fig \[1\].png](Fig%20%5B1%5D.png)"#)
        XCTAssertEqual(documentLink, "![C#.pdf](C%23.pdf)")
    }

    // MARK: Index

    /// While Rebuild Index empties the index, the index is not complete; a link followed
    /// then used to create a duplicate of a note that exists.
    func testIndexBeingRebuiltIsNotComplete() async throws {
        let vault = try makeVault(files: ["Note.md": "text"])
        let workspace = try await openedWorkspace(vault)
        try await waitUntil { workspace.hasCompletedIndexScan && !workspace.isIndexing }

        let rebuilding = Task { @MainActor in await workspace.rebuildIndex() }
        // Lets the rebuild run until it waits for the entries to be removed.
        await Task.yield()
        XCTAssertFalse(workspace.hasCompletedIndexScan)
        await rebuilding.value
        try await waitUntil { workspace.hasCompletedIndexScan && !workspace.isIndexing }
    }

    // MARK: Vault switching

    /// The root used to stay alphabetical when the vault opened had the same sort order
    /// as the one before it.
    func testRootIsSortedInVaultOrderWhenPreviousVaultHadSameOrder() async throws {
        let settings = #"{"fileSortOrder":"alphabeticalReverse"}"#
        let firstVault = try makeVault(files: [".obsidian/app.json": settings, "a.md": "", "b.md": ""])
        let secondVault = try makeVault(files: [".obsidian/app.json": settings, "x.md": "", "y.md": ""])
        let workspace = try await openedWorkspace(firstVault)
        XCTAssertEqual(workspace.rootEntries.map(\.path.name), ["b.md", "a.md"])

        try await workspace.openFolderAsVault(secondVault)

        XCTAssertEqual(workspace.rootEntries.map(\.path.name), ["y.md", "x.md"])
    }

    /// A recording saved again after another vault opened lands in its own vault; that
    /// its note got no embed used to go unmentioned.
    func testRecordingSavedAfterSwitchingVaultsIsReported() async throws {
        let firstVault = try makeVault(files: ["Lecture.md": ""])
        let secondVault = try makeVault()
        let workspace = try await openedWorkspace(firstVault)
        try await workspace.openFolderAsVault(secondVault)

        await workspace.recordingDidFinish(at: firstVault.appendingPathComponent("Lecture Recording 2026-09-23 22-15.m4a"))

        let message = try XCTUnwrap(workspace.errorMessage)
        XCTAssertTrue(message.contains("Lecture Recording 2026-09-23 22-15.m4a"), message)
    }

    // MARK: Recording names

    func testRecordingTimestampTellsMorningFromEveningInEveryRegion() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 10, minute: 15)))
        let evening = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 23, hour: 22, minute: 15)))

        XCTAssertEqual(WorkspaceModel.recordingTimestamp(at: morning), "2026-09-23 10-15")
        XCTAssertEqual(WorkspaceModel.recordingTimestamp(at: evening), "2026-09-23 22-15")
    }

    // MARK: External changes

    /// A sync that keeps reporting changes used to postpone the refresh until it paused.
    func testSteadyExternalChangesRefreshWithinTwoSeconds() {
        let firstReport = Duration.seconds(100)
        XCTAssertEqual(WorkspaceModel.externalRefreshDeadline(firstReport: firstReport, latestReport: firstReport), firstReport + .milliseconds(500))
        XCTAssertEqual(WorkspaceModel.externalRefreshDeadline(firstReport: firstReport, latestReport: firstReport + .seconds(1)), firstReport + .milliseconds(1_500))
        XCTAssertEqual(WorkspaceModel.externalRefreshDeadline(firstReport: firstReport, latestReport: firstReport + .seconds(10)), firstReport + .seconds(2))
    }

    func testManyChangedFilesScanTheWholeVault() throws {
        let vault = try makeVault()
        let changes = Set((1...250).map { fileNumber in vault.appendingPathComponent("Note \(fileNumber).md") })
        XCTAssertEqual(ExternalChangeRefresh(changedLocations: changes, root: vault, maximumFileCount: 200), .wholeVault)
    }

    /// A change reported for one file reads only that file's tab again.
    func testCheckLimitedToChangedFilesLeavesOtherTabsUnread() async throws {
        let vault = try makeVault(files: ["A.md": "first", "B.md": "second"])
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("A.md"))
        let firstSession = try XCTUnwrap(workspace.markdownSession)
        await workspace.open(try VaultPath("B.md"), placement: .newTab)
        let secondSession = try XCTUnwrap(workspace.markdownSession)
        try Data("first, changed".utf8).write(to: vault.appendingPathComponent("A.md"))
        try Data("second, changed".utf8).write(to: vault.appendingPathComponent("B.md"))

        await workspace.checkOpenDocumentsForExternalChanges(limitedTo: [try VaultPath("A.md")])

        XCTAssertEqual(firstSession.text, "first, changed")
        XCTAssertEqual(secondSession.text, "second")
    }

    // MARK: Tabs

    /// Dragging the divider or moving focus within a file changes the layout but not the
    /// focused file; views showing only the file are not redrawn for it.
    func testLayoutChangeThatKeepsFocusedFileLeavesSelectionObserversAlone() async throws {
        let vault = try makeVault(files: ["A.md": "first", "B.md": "second"])
        let workspace = try await openedWorkspace(vault)
        await workspace.open(try VaultPath("A.md"))
        await workspace.open(try VaultPath("B.md"))
        XCTAssertEqual(workspace.selection, try VaultPath("B.md"))
        XCTAssertEqual(workspace.history, workspace.layout.activeTab.history)
        XCTAssertTrue(workspace.history.canGoBack)

        let selectionChanged = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = workspace.selection
            _ = workspace.history
        } onChange: {
            selectionChanged.withLock { changed in changed = true }
        }
        workspace.layout.splitFraction = 0.3
        XCTAssertFalse(selectionChanged.withLock { changed in changed })

        await workspace.goBack()
        XCTAssertTrue(selectionChanged.withLock { changed in changed })
        XCTAssertEqual(workspace.selection, try VaultPath("A.md"))
        XCTAssertEqual(workspace.history, workspace.layout.activeTab.history)
    }
}
