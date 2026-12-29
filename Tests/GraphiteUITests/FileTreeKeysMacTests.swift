/**
 * File: FileTreeKeysMacTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: The Mac file tree answers Finder's keys on its selected row: Return renames in the row (a folder picked
 *              stays the row as it unfolds), ⌘⌫ moves the item to the vault's trash at once and Edit › Undo puts it back,
 *              and deleting for good still asks first. Rows
 *              chosen together are deleted, copied and offered in one menu together. The File menu's file commands act on
 *              the chosen rows while the tree has the keyboard.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// Seen 2026-12-07 in a Debug copy of the Mac app: Return and ⌘⌫ on a selected row did nothing, and Delete always asked in
/// a dialog (`Docs/Mac-UX-todo.md` section 2).
@MainActor
final class FileTreeKeysMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    func testOnlyReturnOrEnterAloneAndCommandDeleteAreTheTreesKeys() {
        XCTAssertEqual(FileTreeKey(keyCode: FileTreeKey.returnKeyCode, modifiers: []), .rename)
        XCTAssertEqual(FileTreeKey(keyCode: FileTreeKey.keypadEnterKeyCode, modifiers: [.numericPad]), .rename,
                       "The keypad's Enter carries the keypad's flag, which is no modifier.")
        XCTAssertNil(FileTreeKey(keyCode: FileTreeKey.returnKeyCode, modifiers: .command), "⌘Return opens in a new tab elsewhere.")
        XCTAssertEqual(FileTreeKey(keyCode: FileTreeKey.deleteKeyCode, modifiers: .command), .delete)
        XCTAssertNil(FileTreeKey(keyCode: FileTreeKey.deleteKeyCode, modifiers: []), "Delete alone is type-select's, as in Finder.")
        XCTAssertNil(FileTreeKey(keyCode: FileTreeKey.deleteKeyCode, modifiers: [.command, .option]))
    }

    func testReturnRenamesTheSelectedRowInPlace() async throws {
        let (_, _, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        try press(FileTreeKey.returnKeyCode, modifiers: [], onRow: 0, of: outlineView)
        let fieldEditor = try XCTUnwrap(outlineView.window?.firstResponder as? NSTextView, "Return starts the row's name field.")
        XCTAssertEqual(fieldEditor.string, "Lecture")
    }

    /// Seen 2026-12-14 in a Debug copy of the Mac app: a folder clicked while a note was open, then unfolded, gave the
    /// selection back to the open note's row as the tree listed the folder, so Return renamed the note, not the folder.
    func testAFolderPickedStaysSelectedWhenItUnfoldsAndReturnRenamesIt() async throws {
        let (workspace, _, outlineView) = try await showTree(files: ["Course/Week 1.md", "Notes.md"], folders: ["Course"])
        await workspace.open(try VaultPath("Notes.md"))
        try await waitUntil("the open note's row is selected") { outlineView.selectedRow == 1 }
        // As a click on the folder's row selects it, then a click on its triangle unfolds it.
        outlineView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        outlineView.expandItem(outlineView.item(atRow: 0))
        try await waitUntil("the folder lists its note") { outlineView.numberOfRows == 3 }
        // The vault changes meanwhile, and the tree lists its open folders again.
        let course = try VaultPath("Course")
        await workspace.listings.listAgain()
        try await waitUntil("the tree is updated with the unfolded folder") { workspace.expandedFolders.contains(course) }
        // The listing ends on the main actor, and the tree's update with it; waiting until the folder's row is listed
        // again lets both run.
        let folderNode = try XCTUnwrap(outlineView.item(atRow: 0) as? FileTreeNode)
        try await waitUntil("the folder is listed again") { outlineView.numberOfRows == 3 && (folderNode.children?.count ?? 0) == 1 }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(outlineView.selectedRow, 0, "The folder stays selected while the note stays open.")
        try press(FileTreeKey.returnKeyCode, modifiers: [], of: outlineView)
        let fieldEditor = try XCTUnwrap(outlineView.window?.firstResponder as? NSTextView, "Return starts the row's name field.")
        XCTAssertEqual(fieldEditor.string, "Course", "Return renames the folder picked, not the open note.")
    }

    /// After a deletion the open note's row, or the next tab's, was highlighted, so a second ⌘⌫ deleted that note. As in
    /// Finder, nothing is, until a file is opened.
    func testNothingIsHighlightedAfterADeletion() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md", "Summary.md"], folders: ["Course"])
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        workspace.vaultSettings.deletionMethod = .vaultTrash
        await workspace.open(try VaultPath("Notes.md"))
        await workspace.open(try VaultPath("Lecture.md"), placement: .newTab)
        try await waitUntil("the open note's row is selected") { outlineView.selectedRow == 1 }

        // A folder, beside the open note.
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 0, of: outlineView)
        try await waitUntil("the folder left the list") { outlineView.numberOfRows == 3 }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(outlineView.selectedRow, -1)
        XCTAssertFalse(controller.answer(.delete), "Nothing is chosen, so nothing more is deleted.")
        XCTAssertEqual(workspace.fileTreeKeyboardSelection, [])

        // The open note itself, whose tab gives way to the other one's.
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 0, of: outlineView)
        try await waitUntil("the other tab is in front") { outlineView.numberOfRows == 2 && workspace.selection?.name == "Notes.md" }
        try await waitUntil("the tree knows the other tab") { controller.state.selection?.name == "Notes.md" }
        XCTAssertEqual(outlineView.selectedRow, -1)
        XCTAssertFalse(controller.answer(.delete))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Notes.md").path))

        await workspace.open(try VaultPath("Summary.md"))
        try await waitUntil("a file opened is highlighted again") { outlineView.selectedRow == 1 }
    }

    /// With nothing highlighted, AppKit's down arrow goes to the first row and its up arrow to the last, which opened a file
    /// far from the one deleted.
    func testTheArrowKeysGoOnFromWhereTheDeletedItemWas() async throws {
        let (workspace, _, outlineView) = try await showTree(files: ["Algebra.md", "Biology.md", "Chemistry.md", "Drawing.md"])
        workspace.vaultSettings.deletionMethod = .vaultTrash
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 2, of: outlineView)
        try await waitUntil("the note left the list") { outlineView.numberOfRows == 3 }
        XCTAssertEqual(outlineView.selectedRow, -1)
        try press(FileTreeKey.downArrowKeyCode, modifiers: [.function, .numericPad], of: outlineView)
        XCTAssertEqual(workspace.fileTreeKeyboardSelection.map(\.path.name), ["Drawing.md"])
        try await waitUntil("the row's note opens") { workspace.selection?.name == "Drawing.md" }

        try press(FileTreeKey.deleteKeyCode, modifiers: .command, of: outlineView)
        try await waitUntil("the last note left the list") { outlineView.numberOfRows == 2 }
        try press(FileTreeKey.upArrowKeyCode, modifiers: [.function, .numericPad], of: outlineView)
        XCTAssertEqual(workspace.fileTreeKeyboardSelection.map(\.path.name), ["Biology.md"])
    }

    /// The highlight went to the open note, or stayed for the next tab's, when the highlighted item left the list by another
    /// app's doing: while the tree has the keyboard, it goes only where the person picks.
    func testNothingIsHighlightedAfterAnotherAppDeletesTheHighlightedFolder() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Algebra.md", "Zoology.md"], folders: ["Biology", "Course"])
        await workspace.open(try VaultPath("Zoology.md"))
        try await waitUntil("the open note's row is selected") { outlineView.selectedRow == 3 }
        outlineView.window?.makeFirstResponder(outlineView)
        outlineView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Course"))
        await workspace.listings.listAgain()
        try await waitUntil("the folder left the list") { outlineView.numberOfRows == 3 }
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(outlineView.selectedRow, -1)
        XCTAssertEqual(workspace.fileTreeKeyboardSelection, [])
        try press(FileTreeKey.upArrowKeyCode, modifiers: [.function, .numericPad], of: outlineView)
        XCTAssertEqual(workspace.fileTreeKeyboardSelection.map(\.path.name), ["Biology"], "The arrows go on from its place.")

        outlineView.deselectAll(nil)
        outlineView.window?.makeFirstResponder(nil)
        XCTAssertEqual(outlineView.selectedRow, 2, "Without the keyboard the open note is highlighted.")
    }

    /// A folder folded with the highlight in it, by its triangle or by Collapse All, gave the highlight to the open note.
    func testNothingIsHighlightedAfterTheHighlightedRowsFolderCloses() async throws {
        let (workspace, _, outlineView) = try await showTree(files: ["Course/Week 1.md", "Notes.md"], folders: ["Course", "Course/Labs"])
        let course = try VaultPath("Course")
        await workspace.open(try VaultPath("Notes.md"))
        for collapsesAll in [false, true] {
            workspace.expandedFolders = [course]
            // Course, Labs, Week 1, Notes.
            try await waitUntil("the folder is open") { outlineView.numberOfRows == 4 }
            outlineView.window?.makeFirstResponder(outlineView)
            outlineView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
            if collapsesAll { workspace.collapseAllFolders() } else { outlineView.collapseItem(outlineView.item(atRow: 0)) }
            try await waitUntil("the folder is closed") { outlineView.numberOfRows == 2 && workspace.expandedFolders.isEmpty }
            await workspace.listings.listAgain()
            await ManualClock.letResumedTasksRun()
            XCTAssertEqual(outlineView.selectedRow, -1, "Collapse All: \(collapsesAll)")
            XCTAssertEqual(workspace.fileTreeKeyboardSelection, [])
            try press(FileTreeKey.upArrowKeyCode, modifiers: [.function, .numericPad], of: outlineView)
            XCTAssertEqual(workspace.fileTreeKeyboardSelection.map(\.path), [course], "The arrows go on from the closed folder.")
        }
    }

    /// The open note moved to another folder left the highlight, and so the next ⌘⌫, to whatever row came next.
    func testNothingIsHighlightedAfterAMoveUntilTheFileIsRevealed() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"], folders: ["Course"])
        let indexFolder = try TemporaryVault.make(prefix: "TreeKeysIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        workspace.index = index
        workspace.hasCompletedIndexScan = true
        let lecture = try VaultPath("Lecture.md"), course = try VaultPath("Course"), movedLecture = try VaultPath("Course/Lecture.md")
        await workspace.open(lecture)
        try await waitUntil("the open note's row is selected") { outlineView.selectedRow == 1 }
        outlineView.window?.makeFirstResponder(outlineView)
        // The folder is open, so the moved note has a row to highlight.
        workspace.expandedFolders = [course]

        await workspace.move(lecture, into: course)
        XCTAssertEqual(workspace.selection, movedLecture)
        try await waitUntil("the note is listed in its new folder") {
            outlineView.numberOfRows == 3 && (outlineView.item(atRow: 1) as? FileTreeNode)?.path == movedLecture
        }
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(outlineView.selectedRow, -1)
        XCTAssertEqual(workspace.fileTreeKeyboardSelection, [])

        workspace.revealCurrentFile()
        try await waitUntil("the file asked for is highlighted") { workspace.fileTreeKeyboardSelection.map(\.path) == [movedLecture] }
    }

    /// The row selected after a deletion is another item's: ⌘⌫ held a moment too long deleted that one too.
    func testCommandDeleteHeldDownDeletesOnce() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        workspace.vaultSettings.deletionMethod = .permanent
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 0, isRepeat: true, of: outlineView)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertNil(workspace.deletionQuestions.item, "A repeat of the key asks for nothing.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Lecture.md").path))
        XCTAssertFalse(FileTreeKey.isRepeat(nil), "A menu item chosen with the pointer deletes.")
    }

    func testCommandDeleteMovesToTheVaultsTrashAtOnceAndEditUndoPutsItBack() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        workspace.vaultSettings.deletionMethod = .vaultTrash
        let lecture = vault.appendingPathComponent("Lecture.md")
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 0, of: outlineView)
        try await waitUntil("the note is in the vault's trash") { !FileManager.default.fileExists(atPath: lecture.path) }
        XCTAssertNil(workspace.deletionQuestions.item, "No dialog: Edit › Undo takes it back.")
        let history = try XCTUnwrap(outlineView.undoManager, "The tree reaches the window's history, as ⌘Z does.")
        try await waitUntil("Edit › Undo names the deletion") { history.canUndo }
        XCTAssertEqual(history.undoActionName, "Delete “Lecture”")

        history.undo()
        try await waitUntil("Undo puts the note back") { FileManager.default.fileExists(atPath: lecture.path) }
    }

    func testCommandDeleteStillAsksBeforeDeletingForGood() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md"])
        workspace.vaultSettings.deletionMethod = .permanent
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, onRow: 0, of: outlineView)
        try await waitUntil("the deletion waits for an answer") { workspace.deletionQuestions.item != nil }
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Lecture.md").path))
        XCTAssertEqual(VaultEntryAction.macDeletionTitle(method: .permanent), "Delete Immediately…")
        XCTAssertEqual(VaultEntryAction.macDeletionTitle(method: .vaultTrash), "Move to Trash")
        XCTAssertEqual(VaultEntryAction.macDeletionTitle(method: .systemTrash), "Move to Trash")
    }

    func testTheFileMenuActsOnTheTreesRowOnlyWhileTheTreeHasTheKeyboard() async throws {
        let (workspace, _, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        let commandDelete = KeyboardShortcut(.delete, modifiers: .command)
        outlineView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        outlineView.window?.makeFirstResponder(outlineView)
        try await waitUntil("the File menu acts on the selected row") { workspace.fileTreeKeyboardSelection.map(\.path.name) == ["Notes.md"] }
        let rowTarget = try XCTUnwrap(workspace.fileMenuTarget)
        XCTAssertTrue(rowTarget.isTreeRow)
        XCTAssertEqual(FileMenuTarget.shortcut(commandDelete, while: rowTarget, orElse: nil), commandDelete, "File › Move to Trash answers ⌘⌫.")

        outlineView.window?.makeFirstResponder(nil)
        XCTAssertEqual(workspace.fileTreeKeyboardSelection, [], "The tree no longer has the keyboard.")
        try await waitUntil("the note the row opened is in front") { workspace.selection?.name == "Notes.md" }
        let fileInFront = try XCTUnwrap(workspace.fileMenuTarget, "The note the row opened is in front.")
        XCTAssertEqual(fileInFront.path?.name, "Notes.md")
        XCTAssertFalse(fileInFront.isTreeRow)
        XCTAssertNil(FileMenuTarget.shortcut(commandDelete, while: fileInFront, orElse: nil), "⌘⌫ is the text's again, deleting to the line's start.")
    }

    func testRowsChosenTogetherOpenNoneAndCommandDeleteTakesThemAllWithOneUndo() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md", "Summary.md"])
        workspace.vaultSettings.deletionMethod = .vaultTrash
        outlineView.window?.makeFirstResponder(outlineView)
        outlineView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        try await waitUntil("the first row's note opens") { workspace.selection?.name == "Lecture.md" }
        outlineView.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: true)
        try await waitUntil("the File menu acts on both rows") { workspace.fileTreeKeyboardSelection.count == 2 }
        XCTAssertEqual(workspace.selection?.name, "Lecture.md", "Choosing a second row opens neither.")
        let target = try XCTUnwrap(workspace.fileMenuTarget)
        XCTAssertEqual(target.paths.map(\.name), ["Lecture.md", "Summary.md"])
        XCTAssertNil(target.path, "Rename, Copy Graphite URL and Bookmark act on one item only.")

        try press(FileTreeKey.deleteKeyCode, modifiers: .command, of: outlineView)
        let chosenFiles = ["Lecture.md", "Summary.md"].map { name in vault.appendingPathComponent(name) }
        try await waitUntil("both notes are in the vault's trash") { chosenFiles.allSatisfy { file in !FileManager.default.fileExists(atPath: file.path) } }
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Notes.md").path), "The row not chosen stays.")
        let history = try XCTUnwrap(outlineView.undoManager)
        try await waitUntil("Edit › Undo takes back both") { history.canUndo }
        history.undo()
        try await waitUntil("one Undo puts both back") { chosenFiles.allSatisfy { file in FileManager.default.fileExists(atPath: file.path) } }
    }

    func testDeletingSeveralRowsForGoodAsksOnceAndTheirMenuActsOnAll() async throws {
        let (workspace, _, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md"])
        workspace.vaultSettings.deletionMethod = .permanent
        outlineView.window?.makeFirstResponder(outlineView)
        outlineView.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
        try press(FileTreeKey.deleteKeyCode, modifiers: .command, of: outlineView)
        try await waitUntil("one question for both") { workspace.deletionQuestions.chosenItems?.count == 2 }
        XCTAssertNil(workspace.deletionQuestions.item)

        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let titles = try XCTUnwrap(controller.menu(forRow: 1)).items.map(\.title)
        XCTAssertTrue(titles.contains("Copy 2 Items"), "\(titles)")
        XCTAssertTrue(titles.contains("Delete Immediately…"), "\(titles)")
        XCTAssertFalse(titles.contains(VaultEntryAction.rename.title(otherSideTitle: "")), "Rename names one item.")

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("FileTreeCopy-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        controller.copyChosenItems(to: pasteboard)
        let copiedFiles = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(copiedFiles?.map(\.lastPathComponent), ["Lecture.md", "Notes.md"], "Edit › Copy gives Finder both files.")
        XCTAssertEqual(MacPastedAttachment.attachments(on: pasteboard).count, 2, "A note pastes a link to each.")
    }

    /// A right-click leaves the keyboard with the note typed in, whose own Undo then took back typing while the file stayed in
    /// the trash.
    func testUndoTakesBackADeletionFromTheRowsMenuWhileANoteIsTypedIn() async throws {
        let (workspace, vault, outlineView) = try await showTree(files: ["Lecture.md", "Notes.md", "Summary.md"])
        workspace.vaultSettings.deletionMethod = .vaultTrash
        let window = try XCTUnwrap(outlineView.window), controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let noteText = MarkdownMacTextView(usingTextLayoutManager: true)
        window.contentView?.addSubview(noteText)

        for (rows, names) in [([1], ["Notes.md"]), ([0, 2], ["Lecture.md", "Summary.md"])] {
            let files = names.map { name in vault.appendingPathComponent(name) }
            if rows.count > 1 { outlineView.selectRowIndexes(IndexSet(rows), byExtendingSelection: false) }
            XCTAssertTrue(window.makeFirstResponder(noteText))
            let menu = try XCTUnwrap(controller.menu(forRow: rows[0]))
            menu.update()
            menu.performActionForItem(at: try XCTUnwrap(menu.items.firstIndex { item in item.title == "Move to Trash" }))
            try await waitUntil("\(names) in the trash") { !files.contains { file in FileManager.default.fileExists(atPath: file.path) } }
            XCTAssertTrue(window.firstResponder === window, "Neither the note nor the tree, where a ⌘⌫ meant for the note deletes a file.")
            let history = try XCTUnwrap(window.firstResponder?.undoManager)
            try await waitUntil("Edit › Undo names the deletion") { history.canUndo }
            history.undo()
            try await waitUntil("one Undo puts \(names) back") { files.allSatisfy { file in FileManager.default.fileExists(atPath: file.path) } }
            try await waitUntil("the tree lists them again") { outlineView.numberOfRows == 3 }
        }
    }

    func testAnItemInsideAChosenFolderGoesWithItsFolder() throws {
        let paths = try ["Course", "Course/Lecture.md", "Notes.md", "Coursework.md"].map { raw in try VaultPath(raw) }
        XCTAssertEqual(WorkspaceModel.outermost(paths).map(\.rawValue), ["Course", "Notes.md", "Coursework.md"])
    }

    func testAFolderDroppedFromAnotherVaultBringsItsItemsOnce() {
        let folder = URL(fileURLWithPath: "/Vault/Course"), note = URL(fileURLWithPath: "/Vault/Course/Week 1.md")
        let other = URL(fileURLWithPath: "/Vault/Coursework.md")
        XCTAssertEqual(WorkspaceModel.outermost([folder, note, other]), [folder, other])
    }

    /// The order changed again while the folder was being listed for the first change: its rows kept the first order (HUNT-476).
    func testAFolderWhoseOrderChangesWhileItIsListedIsListedAgain() async throws {
        let (workspace, _, outlineView) = try await showTree(files: ["Course/A.md", "Course/B.md"], folders: ["Course"])
        outlineView.expandItem(outlineView.item(atRow: 0))
        func shownNames() -> [String] {
            (1..<max(outlineView.numberOfRows, 1)).compactMap { row in (outlineView.item(atRow: row) as? FileTreeNode)?.path.name }
        }
        try await waitUntil("the folder lists its notes") { shownNames() == ["A.md", "B.md"] && workspace.expandedFolders.count == 1 }
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        // The first listing cannot end before the second change: both are made in one turn of the main actor.
        var state = controller.state
        state.sortOrder = .byModifiedTime
        controller.update(state)
        state.sortOrder = .alphabeticalReverse
        controller.update(state)
        try await waitUntil("the folder is in the latest order") { shownNames() == ["B.md", "A.md"] }
    }

    /// With no window open, Settings showed the vaults in a workspace no window has, so nothing happened (HUNT-477).
    func testManageVaultsWithNoWindowOpensOneThatShowsTheVaults() throws {
        let services = try IsolatedWorkspaceDevice.make(for: self).makeServices()
        let frontmostWindow = FrontmostWindow(processServices: services)
        var openedCount = 0
        frontmostWindow.manageVaults { openedCount += 1 }
        XCTAssertEqual(openedCount, 1)
        XCTAssertFalse(frontmostWindow.workspaceWithoutWindow.isVaultManagerPresented)

        let opened = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        frontmostWindow.workspace = opened
        XCTAssertTrue(opened.isVaultManagerPresented, "The window opened for it shows the vaults.")
        opened.isVaultManagerPresented = false
        frontmostWindow.workspace = opened
        XCTAssertFalse(opened.isVaultManagerPresented, "Only once.")
        frontmostWindow.manageVaults { openedCount += 1 }
        XCTAssertTrue(opened.isVaultManagerPresented)
        XCTAssertEqual(openedCount, 1, "A window that is open shows them itself.")
    }

    /// HUNT-613: Settings and the window of notes both showed the alert of a problem.
    func testAProblemShowsInSettingsOrInTheWindowOfNotesNotInBoth() throws {
        let services = try IsolatedWorkspaceDevice.make(for: self).makeServices()
        let frontmostWindow = FrontmostWindow(processServices: services)
        frontmostWindow.isSettingsInFront = true
        XCTAssertTrue(frontmostWindow.showsProblemsInSettings(of: ObjectIdentifier(frontmostWindow.workspaceWithoutWindow)), "Settings alone shows its own.")

        let firstWindow = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        let secondWindow = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        frontmostWindow.workspace = firstWindow
        XCTAssertFalse(frontmostWindow.showsProblemsInSettings(of: ObjectIdentifier(firstWindow)), "The window of notes is in front of Settings.")
        frontmostWindow.isSettingsInFront = true
        XCTAssertTrue(frontmostWindow.showsProblemsInSettings(of: ObjectIdentifier(firstWindow)))
        XCTAssertFalse(frontmostWindow.showsProblemsInSettings(of: ObjectIdentifier(secondWindow)), "Another window shows its own problems.")
        frontmostWindow.workspace = firstWindow
        XCTAssertFalse(frontmostWindow.showsProblemsInSettings(of: ObjectIdentifier(firstWindow)), "A click on the window that was in front before Settings.")
    }

    /// Another window coming to the front closed the sheet open in Settings, with what was typed in it (HUNT-885).
    func testSettingsStaysWithItsWindowWhileASheetIsOpenInIt() throws {
        let services = try IsolatedWorkspaceDevice.make(for: self).makeServices()
        let frontmostWindow = FrontmostWindow(processServices: services)
        var editedWindow: WorkspaceModel? = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        let otherWindow = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        let editedIdentifier = try ObjectIdentifier(XCTUnwrap(editedWindow))
        frontmostWindow.workspace = editedWindow
        frontmostWindow.settingsSheetChanged(isShown: true)

        frontmostWindow.workspace = otherWindow
        XCTAssertEqual(ObjectIdentifier(frontmostWindow.settingsWorkspace), editedIdentifier)
        editedWindow = nil
        XCTAssertEqual(ObjectIdentifier(frontmostWindow.settingsWorkspace), editedIdentifier, "Its window closed, and the sheet can still be saved.")

        frontmostWindow.settingsSheetChanged(isShown: false)
        XCTAssertTrue(frontmostWindow.settingsWorkspace === otherWindow, "Settings follows the front window again.")
        frontmostWindow.workspace = nil
        XCTAssertTrue(frontmostWindow.settingsWorkspace === frontmostWindow.workspaceWithoutWindow)
    }

    // MARK: Support

    private func press(_ keyCode: UInt16, modifiers: NSEvent.ModifierFlags, onRow row: Int? = nil, isRepeat: Bool = false, of outlineView: NSOutlineView) throws {
        if let row { outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
        outlineView.window?.makeFirstResponder(outlineView)
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                                   windowNumber: outlineView.window?.windowNumber ?? 0, context: nil, characters: "",
                                                   charactersIgnoringModifiers: "", isARepeat: isRepeat, keyCode: keyCode))
        outlineView.keyDown(with: event)
    }

    /// - Parameter folders: Made first, so `files` may be inside them; the tree shows the vault's top level.
    private func showTree(files: [String], folders: [String] = []) async throws -> (WorkspaceModel, URL, NSOutlineView) {
        let vault = try TemporaryVault.make(prefix: "TreeKeysVault", for: self).root
        for folder in folders { try FileManager.default.createDirectory(at: vault.appendingPathComponent(folder), withIntermediateDirectories: true) }
        for file in files { try Data("# \(file)\n".utf8).write(to: vault.appendingPathComponent(file)) }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        await workspace.listings.listAgain()
        let sidebar = VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NavigationStack { sidebar })
        window.showInvisibly()
        windows.append(window)
        var outlineView: NSOutlineView?
        try await waitUntil("the tree lists the files") {
            outlineView = Self.allViews(in: window.contentView).lazy.compactMap { view in view as? FileTreeOutlineView }.first
            return outlineView?.numberOfRows == (folders + files).filter { path in !path.contains("/") }.count
        }
        return (workspace, vault, try XCTUnwrap(outlineView))
    }

    private static func allViews(in view: NSView?) -> [NSView] {
        guard let view else { return [] }
        return [view] + view.subviews.flatMap(allViews)
    }
}
#endif
