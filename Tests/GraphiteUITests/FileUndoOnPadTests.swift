/**
 * File: FileUndoOnPadTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Undo instead of asking on the iPad: when deleting asks first on each device, the sentences of a batch's offer,
 *              one offer for several deleted or moved files, the window's undo history, the swipe actions of a row, the
 *              Select bar's wording and the preview of a file row.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 31/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// What deleting asks on each device, and the offers of the file list.
@MainActor
final class FileUndoOnPadTests: XCTestCase {
    // MARK: Deleting on the iPad

    func testTheIPadDeletesFromTheSidebarAtOnceWhenTheUndoBarIsVisible() {
        for method in [DeletionMethod.systemTrash, .vaultTrash] {
            XCTAssertFalse(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, undoIsVisible: true), "\(method)")
        }
    }

    func testTheIPadStillAsksBeforeDeletingForGood() {
        XCTAssertTrue(FileDeletionPolicy.asksFirst(method: .permanent, confirmsDeletion: true, undoIsVisible: true))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .permanent, confirmsDeletion: false, undoIsVisible: true),
                       "Confirm file deletion, switched off, is kept.")
    }

    /// Like the iPhone: iCloud Drive's trash and a file provider's are out of Graphite's reach, so no Undo would come.
    func testTheIPadAsksBeforeDeletingIntoATrashItCannotUndoFrom() {
        XCTAssertTrue(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: true, undoIsVisible: true, trashIsUndoable: false))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .systemTrash, confirmsDeletion: true, undoIsVisible: true, trashIsUndoable: true))
        XCTAssertFalse(FileDeletionPolicy.asksFirst(method: .vaultTrash, confirmsDeletion: true, undoIsVisible: true, trashIsUndoable: false),
                       "The vault's own trash is the vault's folder: Undo reaches it wherever the vault lives.")
    }

    func testTheIPadAsksWhereNoUndoBarIsOnScreen() {
        for method in DeletionMethod.allCases {
            XCTAssertTrue(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, undoIsVisible: false), "\(method)")
            XCTAssertFalse(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: false, undoIsVisible: false), "\(method)")
        }
    }

    /// Since 2026-12-07 the Mac's file tree deletes as the iPad's sidebar does, and Edit › Undo takes it back.
    func testOnlyThePhoneKeepsFileActionsOutOfTheWindowsHistory() {
        XCTAssertFalse(SettingsDevice.phone.takesBackFileActionsInWindowHistory)
        XCTAssertTrue(SettingsDevice.pad.takesBackFileActionsInWindowHistory)
        XCTAssertTrue(SettingsDevice.mac.takesBackFileActionsInWindowHistory)
    }

    func testThePhonesAnswersAreTheSameAsBefore() {
        for method in DeletionMethod.allCases {
            for trashIsUndoable in [true, false] {
                XCTAssertEqual(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, undoIsVisible: true, trashIsUndoable: trashIsUndoable),
                               method == .permanent || (method == .systemTrash && !trashIsUndoable), "\(method) \(trashIsUndoable)")
                XCTAssertTrue(FileDeletionPolicy.asksFirst(method: method, confirmsDeletion: true, undoIsVisible: false, trashIsUndoable: trashIsUndoable))
            }
        }
    }

    func testOnlyTheMacHasNoUndoBar() {
        XCTAssertTrue(SettingsDevice.phone.showsFileUndoBar)
        XCTAssertTrue(SettingsDevice.pad.showsFileUndoBar)
        XCTAssertFalse(SettingsDevice.mac.showsFileUndoBar)
    }

    // MARK: Sentences

    func testABatchSaysHowManyItemsAndWhere() throws {
        let location = URL(fileURLWithPath: "/tmp/trash/A.md")
        func deletion(_ name: String) throws -> FileUndoAction { .deletion(path: try VaultPath(name), removedFiles: [], trashedLocation: location) }
        XCTAssertEqual(FileUndoAction.batch([try deletion("A.md"), try deletion("B.md"), try deletion("C.md")]).message, "Deleted 3 items")
        XCTAssertEqual(FileUndoAction.batch([try deletion("A.md"), try deletion("B.md")]).historyName, "Delete 2 Items")
        let toArchive = FileUndoAction.batch([.move(from: try VaultPath("A.md"), to: try VaultPath("Archive/A.md")),
                                              .move(from: try VaultPath("B.md"), to: try VaultPath("Archive/B.md"))])
        XCTAssertEqual(toArchive.message, "Moved 2 items to Archive")
        XCTAssertEqual(toArchive.historyName, "Move 2 Items")
        let toTwoPlaces = FileUndoAction.batch([.move(from: try VaultPath("A.md"), to: try VaultPath("One/A.md")),
                                                .move(from: try VaultPath("B.md"), to: try VaultPath("Two/B.md"))])
        XCTAssertEqual(toTwoPlaces.message, "Moved 2 items")
    }

    func testTheWindowsUndoItemNamesTheStep() throws {
        let location = URL(fileURLWithPath: "/tmp/trash/Note.md")
        XCTAssertEqual(FileUndoAction.deletion(path: try VaultPath("Notes/Note.md"), removedFiles: [], trashedLocation: location).historyName, "Delete “Note”")
        XCTAssertEqual(FileUndoAction.move(from: try VaultPath("Old.md"), to: try VaultPath("Archive/Old.md")).historyName, "Move “Old”")
        XCTAssertEqual(FileUndoAction.move(from: try VaultPath("Old.md"), to: try VaultPath("New.md")).historyName, "Rename “Old”")
    }

    func testMergingKeepsTheOrderOfTheActions() throws {
        let first = FileUndoAction.move(from: try VaultPath("A.md"), to: try VaultPath("F/A.md"))
        let second = FileUndoAction.move(from: try VaultPath("B.md"), to: try VaultPath("F/B.md"))
        let third = FileUndoAction.move(from: try VaultPath("C.md"), to: try VaultPath("F/C.md"))
        XCTAssertEqual(first.merged(with: second), .batch([first, second]))
        XCTAssertEqual(first.merged(with: second).merged(with: third), .batch([first, second, third]))
    }

    // MARK: One offer for several items

    func testSeveralActionsOfOneBatchMakeOneOffer() async throws {
        let model = FileUndoModel()
        await model.offerOneUndo {
            model.present(.move(from: try! VaultPath("A.md"), to: try! VaultPath("F/A.md")))
            XCTAssertNil(model.offer, "Nothing is offered until the batch is done.")
            model.present(.move(from: try! VaultPath("B.md"), to: try! VaultPath("F/B.md")))
            return []
        }
        XCTAssertEqual(model.offer?.message, "Moved 2 items to F")
    }

    func testOneActionOfABatchIsOfferedAsItself() async throws {
        let model = FileUndoModel()
        await model.offerOneUndo {
            model.present(.move(from: try! VaultPath("A.md"), to: try! VaultPath("F/A.md")))
            return []
        }
        XCTAssertEqual(model.offer?.message, "Moved “A” to F")
    }

    func testABatchThatDidNothingLeavesTheLastOfferAlone() async throws {
        let model = FileUndoModel()
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        let offer = model.offer?.id
        await model.offerOneUndo { [] }
        XCTAssertEqual(model.offer?.id, offer)
    }

    func testAMoveThatWaitedForTheAnswerJoinsTheOfferOfItsBatch() async throws {
        let model = FileUndoModel()
        let late = try VaultPath("B.md")
        await model.offerOneUndo {
            model.present(.move(from: try! VaultPath("A.md"), to: try! VaultPath("F/A.md")))
            return [late]
        }
        XCTAssertEqual(model.offer?.message, "Moved “A” to F")
        model.present(.move(from: late, to: try VaultPath("F/B.md")))
        XCTAssertEqual(model.offer?.message, "Moved 2 items to F")
        // Another action ends the batch.
        model.present(.move(from: try VaultPath("C.md"), to: try VaultPath("G/C.md")))
        XCTAssertEqual(model.offer?.message, "Moved “C” to G")
    }

    func testTheLastActionStaysTakeableAfterTheBarHasLeft() throws {
        let model = FileUndoModel()
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        model.leaveBecauseTheListScrolled()
        XCTAssertNil(model.offer)
        XCTAssertNotNil(model.lastAction, "The window's Undo still takes it back.")
        model.clear()
        XCTAssertNil(model.lastAction)
    }

    // MARK: The window's undo history

    private func settle() { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05)) }

    func testTheLastActionIsTheWindowsUndoAndRunsTheBarsUndo() async throws {
        let model = FileUndoModel()
        let history = UndoManager()
        var takeBackCount = 0
        model.useWindowHistory(history) { takeBackCount += 1 }
        model.present(.move(from: try VaultPath("Old.md"), to: try VaultPath("Archive/Old.md")))
        settle()
        XCTAssertTrue(history.canUndo)
        XCTAssertEqual(history.undoActionName, "Move “Old”")
        history.undo()
        try await waitUntil("the bar's Undo ran") { takeBackCount == 1 }
        XCTAssertEqual(takeBackCount, 1)
        XCTAssertFalse(history.canRedo, "A file action has no redo.")
    }

    func testANewActionReplacesTheWindowsUndoAndClearingTakesItAway() throws {
        let model = FileUndoModel()
        let history = UndoManager()
        model.useWindowHistory(history) {}
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        settle()
        model.present(.move(from: try VaultPath("B.md"), to: try VaultPath("C.md")))
        settle()
        XCTAssertEqual(history.undoActionName, "Rename “B”")
        model.clear()
        settle()
        XCTAssertFalse(history.canUndo)
    }

    func testAnActionTakenBackByTheUndoItselfIsNotRegisteredAgain() throws {
        let model = FileUndoModel()
        let history = UndoManager()
        model.useWindowHistory(history) {}
        model.isUndoing = true
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        settle()
        XCTAssertFalse(history.canUndo)
    }

    func testWithoutAWindowHistoryNothingIsRegistered() throws {
        let model = FileUndoModel()
        model.present(.move(from: try VaultPath("A.md"), to: try VaultPath("B.md")))
        XCTAssertNotNil(model.offer)
    }

    // MARK: Swipe actions

    func testARowSwipesAsThePhonesDoes() {
        XCTAssertEqual(FileRowSwipePlan.trailing, [.delete, .moveTo], "Delete, which a full swipe performs, then Move.")
        XCTAssertEqual(FileRowSwipePlan.leading(isBookmarked: false), .bookmark)
        XCTAssertEqual(FileRowSwipePlan.leading(isBookmarked: true), .removeBookmark)
        XCTAssertNil(FileRowSwipePlan.leading(isBookmarked: nil), "No Bookmark while the core plugin is off.")
        XCTAssertEqual(FileRowSwipePlan.tint(of: .delete), .red)
        XCTAssertEqual(FileRowSwipePlan.tint(of: .moveTo), .indigo)
        XCTAssertEqual(FileRowSwipePlan.tint(of: .bookmark), .orange)
    }

    func testTheIPadAndThePhoneHaveSwipesAndTheMacDoesNot() {
        XCTAssertTrue(FileRowSwipePlan.isOffered(on: .phone))
        XCTAssertTrue(FileRowSwipePlan.isOffered(on: .pad))
        XCTAssertFalse(FileRowSwipePlan.isOffered(on: .mac))
    }

    // MARK: Select

    func testTheSelectBarCountsTheFilesPicked() {
        XCTAssertEqual(SidebarPickingBar.countText(0), "Pick Files")
        XCTAssertEqual(SidebarPickingBar.countText(1), "1 File")
        XCTAssertEqual(SidebarPickingBar.countText(3), "3 Files")
        XCTAssertEqual(SidebarPickingBar.deletionTitle(3), "Delete 3 Items?")
    }
}

/// Moving and deleting several files at once, against a real vault folder, with one Undo.
@MainActor
final class WorkspaceFileBatchTests: XCTestCase {
    private var folders: [URL] = []

    override func tearDown() async throws {
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
        folders = []
    }

    private func makeWorkspace(files: [String: String]) async throws -> (WorkspaceModel, URL) {
        let vault = try TemporaryVault.make(prefix: "FileBatchVault", for: self).root
        folders.append(vault)
        for (relativePath, contents) in files {
            let location = vault.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        let indexFolder = try TemporaryVault.make(prefix: "FileBatchIndex", for: self).root
        folders.append(indexFolder)
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        workspace.vaultSettings.deletionMethod = .vaultTrash
        return (workspace, vault)
    }

    private func exists(_ relativePath: String, in vault: URL) -> Bool {
        FileManager.default.fileExists(atPath: vault.appendingPathComponent(relativePath).path)
    }

    func testDeletingSeveralFilesOffersOneUndoThatPutsAllOfThemBack() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b", "C.md": "c"])
        await workspace.delete([try VaultPath("A.md"), try VaultPath("B.md")])
        XCTAssertNil(workspace.errorMessage)
        XCTAssertFalse(exists("A.md", in: vault))
        XCTAssertFalse(exists("B.md", in: vault))
        XCTAssertTrue(exists("C.md", in: vault))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Deleted 2 items")

        await workspace.undoLastFileAction()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(exists("A.md", in: vault))
        XCTAssertTrue(exists("B.md", in: vault))
        XCTAssertNil(workspace.fileUndo.offer)
        XCTAssertNil(workspace.fileUndo.lastAction)
    }

    /// Told after each item, the lists took about as long as the deletions.
    func testTheListsFollowManyDeletionsAndTheirUndoInGroups() async throws {
        let chosenNames = (10..<30).map { number in "Chosen \(number).md" }
        let (workspace, vault) = try await makeWorkspace(files: Dictionary(uniqueKeysWithValues: (chosenNames + ["Kept.md"]).map { name in (name, name) }))
        await workspace.listings.listAgain()
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.name), chosenNames + ["Kept.md"])

        await workspace.delete(try chosenNames.map(VaultPath.init))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.name), ["Kept.md"])
        XCTAssertEqual(workspace.listings.folderVersions[.root], 2, "Once for 16 items and once for the last 4.")

        // One name is taken meanwhile: that item stays in the trash, and the others are listed.
        try Data("new".utf8).write(to: vault.appendingPathComponent(chosenNames[3]))
        await workspace.undoLastFileAction()
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(workspace.listings.folderVersions[.root], 4)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.name), chosenNames.filter { name in name != chosenNames[3] } + ["Kept.md"])
        XCTAssertNotNil(workspace.fileUndo.offer, "The one left can be tried again.")
    }

    /// The items left went on being deleted by their paths, in the vault opened meanwhile.
    func testDeletingSeveralFilesStopsWhenAnotherVaultIsOpened() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b"])
        let otherVault = try TemporaryVault.make(prefix: "FileUndoOtherVault", files: ["A.md": "other a", "B.md": "other b"], for: self)
        // A second window whose save takes so long that the first one opens the other vault meanwhile.
        let slowWindow = OpenWindow(name: { "Slow" }, isRecording: { false }, saveOpenDocuments: {},
                                    keepUnsavedDocuments: { _ in true }, presentProblem: { _ in }, hasVaultOpen: { _ in false },
                                    openVaultIdentifier: { nil }, hasFileInTab: { _ in false }, follow: { _ in }, corePluginDidSwitch: { _, _ in },
                                    saveEdits: { _ in
                                        workspace.folderAccess = FolderAccess(root: otherVault.root)
                                        workspace.store = VaultStore(root: otherVault.root)
                                    })
        workspace.processServices.openWindows.add(slowWindow)

        await workspace.delete([try VaultPath("A.md"), try VaultPath("B.md")])

        withExtendedLifetime(slowWindow) {}
        for name in ["A.md", "B.md"] {
            XCTAssertTrue(exists(name, in: otherVault.root), "\(name) of the vault opened meanwhile stays.")
            XCTAssertTrue(exists(name, in: vault))
        }
        XCTAssertNil(workspace.fileUndo.offer)
    }

    func testMovingSeveralFilesOffersOneUndoThatMovesAllOfThemBack() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b", "Archive/Old.md": "o"])
        await workspace.move([try VaultPath("A.md"), try VaultPath("B.md")], into: try VaultPath("Archive"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(exists("Archive/A.md", in: vault))
        XCTAssertTrue(exists("Archive/B.md", in: vault))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved 2 items to Archive")

        await workspace.undoLastFileAction()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(exists("A.md", in: vault))
        XCTAssertTrue(exists("B.md", in: vault))
        XCTAssertFalse(exists("Archive/A.md", in: vault))
    }

    /// The library's "Move" sheet hands a folder and a note chosen together to the same batch as the sidebar's Select does.
    func testALibraryMoveOfAFolderAndANoteIsOneOfferThatRestoresBoth() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Course/Slides.md": "s", "Note.md": "n", "Archive/Old.md": "o"])
        await workspace.move([try VaultPath("Course"), try VaultPath("Note.md")], into: try VaultPath("Archive"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(exists("Archive/Course/Slides.md", in: vault))
        XCTAssertTrue(exists("Archive/Note.md", in: vault))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved 2 items to Archive")

        await workspace.undoLastFileAction()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(exists("Course/Slides.md", in: vault))
        XCTAssertTrue(exists("Note.md", in: vault))
        XCTAssertFalse(exists("Archive/Course", in: vault))
        XCTAssertNil(workspace.fileUndo.offer)
    }

    func testAFileThatCannotMoveIsReportedAndTheOthersStillMoveWithOneOffer() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b", "Archive/B.md": "taken"])
        await workspace.move([try VaultPath("A.md"), try VaultPath("B.md")], into: try VaultPath("Archive"))
        XCTAssertEqual(workspace.errorMessage, "“Archive/B.md” already exists.")
        XCTAssertTrue(exists("Archive/A.md", in: vault))
        XCTAssertTrue(exists("B.md", in: vault))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved “A” to Archive")
    }

    /// Each message replaced the one before, so only the last file that stayed was named.
    func testEveryFileThatCannotMoveIsNamed() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b", "C.md": "c", "Archive/A.md": "taken", "Archive/B.md": "taken"])
        await workspace.move([try VaultPath("A.md"), try VaultPath("B.md"), try VaultPath("C.md")], into: try VaultPath("Archive"))
        XCTAssertEqual(workspace.errorMessage, "“Archive/A.md” already exists.\n\n“Archive/B.md” already exists.")
        XCTAssertTrue(exists("Archive/C.md", in: vault))
    }

    func testMovesThatAskAboutLinksJoinOneOfferOnceAnswered() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b", "Linker.md": "[a](A.md) [b](B.md)", "Sub/Existing.md": ""])
        await workspace.move([try VaultPath("A.md"), try VaultPath("B.md")], into: try VaultPath("Sub"))
        let first = try XCTUnwrap(workspace.linkUpdateQuestions.current)
        await workspace.resolve(first, updatesLinks: true)
        let second = try XCTUnwrap(workspace.linkUpdateQuestions.current)
        await workspace.resolve(second, updatesLinks: true)
        XCTAssertTrue(exists("Sub/A.md", in: vault))
        XCTAssertTrue(exists("Sub/B.md", in: vault))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved 2 items to Sub")

        // Moving back asks "Update links?" again, as the links now name the new places; each question is answered in turn.
        await workspace.undoLastFileAction()
        while let question = workspace.linkUpdateQuestions.current { await workspace.resolve(question, updatesLinks: true) }
        XCTAssertTrue(exists("A.md", in: vault))
        XCTAssertTrue(exists("B.md", in: vault))
    }

    /// The library's drag onto a folder and its Delete hand all their items to one batch, so one Undo brings all of them back.
    func testTheLibrarysDragMoveAndDeleteAreOneOfferEach() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "B.md": "b", "C.md": "c", "Archive/Old.md": "o"])
        let actions = workspace.libraryActions(openFile: { _ in }, requestCreation: { _, _ in })
        actions.moveItems([try VaultPath("A.md"), try VaultPath("B.md")], try VaultPath("Archive"))
        try await waitUntil("the drag-move's one offer") { workspace.fileUndo.offer?.message == "Moved 2 items to Archive" }
        XCTAssertTrue(exists("Archive/A.md", in: vault))
        XCTAssertTrue(exists("Archive/B.md", in: vault))

        actions.deleteItems([try VaultPath("Archive/A.md"), try VaultPath("C.md")])
        try await waitUntil("the delete's one offer") { workspace.fileUndo.offer?.message == "Deleted 2 items" }
        await workspace.undoLastFileAction()
        XCTAssertTrue(exists("Archive/A.md", in: vault))
        XCTAssertTrue(exists("C.md", in: vault))
    }

    /// A daily note deleted and made again: the new one stays, and Undo can be tried again once its name is free.
    func testUndoOfADeletionKeepsItsOfferWhileAnotherFileHasTheName() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "first", "B.md": "b"])
        await workspace.delete([try VaultPath("A.md"), try VaultPath("B.md")])
        try Data("second".utf8).write(to: vault.appendingPathComponent("A.md"))

        await workspace.undoLastFileAction()
        XCTAssertEqual(workspace.errorMessage, "“A.md” could not be put back, because “A.md” exists again. Rename or move that one, then undo again.")
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("A.md"), encoding: .utf8), "second")
        XCTAssertTrue(exists("B.md", in: vault))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Deleted “A”")

        workspace.errorMessage = nil
        try FileManager.default.moveItem(at: vault.appendingPathComponent("A.md"), to: vault.appendingPathComponent("New.md"))
        await workspace.undoLastFileAction()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("A.md"), encoding: .utf8), "first")
        XCTAssertNil(workspace.fileUndo.lastAction)
    }

    /// The folder locked or read-only since: the item is still in the trash, whose folder no list shows.
    func testUndoOfADeletionRefusedByItsFolderCanBeTriedAgain() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Course/A.md": "first", "Course/B.md": "b"])
        await workspace.delete(try VaultPath("Course/A.md"))
        let folder = vault.appendingPathComponent("Course")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // For the clean-up alone.
        await workspace.undoLastFileAction()
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Deleted “A”")

        workspace.errorMessage = nil
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        await workspace.undoLastFileAction()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(exists("Course/A.md", in: vault))
        XCTAssertNil(workspace.fileUndo.lastAction)
    }

    func testUndoOfAMoveKeepsItsOfferWhileAnotherFileHasTheName() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "first", "Archive/Old.md": "o"])
        await workspace.move([try VaultPath("A.md")], into: try VaultPath("Archive"))
        try Data("second".utf8).write(to: vault.appendingPathComponent("A.md"))

        await workspace.undoLastFileAction()
        XCTAssertEqual(workspace.errorMessage, "“A.md” already exists.")
        XCTAssertTrue(exists("Archive/A.md", in: vault))
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved “A” to Archive")

        workspace.errorMessage = nil
        try FileManager.default.removeItem(at: vault.appendingPathComponent("A.md"))
        await workspace.undoLastFileAction()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("A.md"), encoding: .utf8), "first")
    }

    /// A move back refused because the vault was still being read said to try again, but its Undo had gone; so it had when
    /// the question about links was dismissed.
    func testUndoOfAMoveKeepsItsOfferWhateverRefusesIt() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "Linker.md": "[a](A.md)", "Archive/Old.md": "o"])
        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.move([try VaultPath("A.md")], into: try VaultPath("Archive"))
        XCTAssertTrue(exists("Archive/A.md", in: vault))

        workspace.indexScan.hasFinished = false
        await workspace.undoLastFileAction()
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved “A” to Archive")

        workspace.errorMessage = nil
        workspace.indexScan.hasFinished = true
        workspace.vaultSettings.updatesLinksAutomatically = false
        await workspace.undoLastFileAction()
        XCTAssertNotNil(workspace.linkUpdateQuestions.current, "Moving it back asks about the link.")
        workspace.linkUpdateQuestions.current = nil
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Moved “A” to Archive", "Dismissing the question leaves the Undo.")

        workspace.vaultSettings.updatesLinksAutomatically = true
        await workspace.undoLastFileAction()
        XCTAssertTrue(exists("A.md", in: vault))
        XCTAssertNil(workspace.fileUndo.lastAction)
    }

    /// Nothing is left to undo once the moved file has gone: its Undo must not come back with an error each time.
    func testUndoOfAMoveIsForgottenOnceTheFileHasGone() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a", "Archive/Old.md": "o"])
        await workspace.move([try VaultPath("A.md")], into: try VaultPath("Archive"))
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Archive/A.md"))
        await workspace.undoLastFileAction()
        XCTAssertNil(workspace.fileUndo.lastAction)
    }

    func testDeletingOneFileFromTheListStaysASingleOffer() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["A.md": "a"])
        await workspace.delete([try VaultPath("A.md")])
        XCTAssertEqual(workspace.fileUndo.offer?.message, "Deleted “A”")
    }

    func testTheOffersLastActionIsTakenBackEvenAfterTheBarLeft() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["A.md": "a"])
        await workspace.delete(try VaultPath("A.md"))
        workspace.fileUndo.leaveBecauseTheListScrolled()
        XCTAssertNil(workspace.fileUndo.offer)
        await workspace.undoLastFileAction()
        XCTAssertTrue(exists("A.md", in: vault))
    }
}

/// The preview a file row's menu shows.
@MainActor
final class FileRowPreviewContentTests: XCTestCase {
    func testANoteInAFolderShowsItsText() async throws {
        let reading = try await LinkPreviewTestVault.reading(for: self)
        let content = await FileRowPreviewContent.load(path: try VaultPath("Other.md"), reading: reading)
        guard case .page(let page, _, _) = content else { return XCTFail("A page: \(content)") }
        XCTAssertTrue(LinkPreviewTestVault.text(of: page.blocks).contains("Intro."))
    }

    func testAPictureInAFolderShowsItself() async throws {
        let reading = try await LinkPreviewTestVault.reading(for: self)
        let content = await FileRowPreviewContent.load(path: try VaultPath("Pictures/Photo.png"), reading: reading)
        guard case .page(let page, _, _) = content, case .image = try XCTUnwrap(page.blocks.first) else { return XCTFail("A picture: \(content)") }
    }

    func testAPDFAndANoteTooLargeToEmbedShowTheirNameOnly() async throws {
        let reading = try await LinkPreviewTestVault.reading(for: self)
        for name in ["Lecture.pdf", "Big.md"] {
            let content = await FileRowPreviewContent.load(path: try VaultPath(name), reading: reading)
            guard case .nameOnly = content else { return XCTFail("\(name): \(content)") }
        }
    }

    func testWithoutAVaultThereIsNothingToDraw() async throws {
        let content = await FileRowPreviewContent.load(path: try VaultPath("Other.md"), reading: nil)
        guard case .nameOnly = content else { return XCTFail("\(content)") }
    }
}
