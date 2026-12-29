/**
 * File: UiFileTreeInlineNamingMacTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: The Mac file tree names new items and renames in its own rows, as VSCodium's explorer does, and the
 *              sheets stand in when no tree is on screen.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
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

@MainActor
final class UiFileTreeInlineNamingMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    /// New Note in a folded folder opens it and adds an empty field in its row of the tree, where the folder's files
    /// begin; Return makes the note there and the row goes.
    func testANewNoteIsNamedInARowOfItsFolder() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Course/Week 1.md", "Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }
        let course = try VaultPath("Course")

        XCTAssertTrue(workspace.beginNamingInFileTree(.note, in: course))
        try await waitUntil { outlineView.numberOfRows == 4 }
        XCTAssertTrue(workspace.expandedFolders.contains(course))
        XCTAssertTrue(outlineView.item(atRow: 1) is FileTreeNewItemRow, "The field is the folder's first file.")
        let cell = try XCTUnwrap(outlineView.view(atColumn: 0, row: 1, makeIfNecessary: false) as? FileTreeCellView)
        XCTAssertTrue(cell.showsNameField)
        let fieldEditor = try typingEditor(in: outlineView)
        XCTAssertEqual(fieldEditor.string, "")

        fieldEditor.insertText("Week 2", replacementRange: fieldEditor.selectedRange())
        fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertFalse(outlineView.item(atRow: 1) is FileTreeNewItemRow)
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Week 2.md").path) }
        XCTAssertNil(workspace.fileSheet)
    }

    /// The vault's folder for new notes two levels down, inside folders never opened: they open one level at a time as
    /// their contents are listed, and the field appears in the deepest. A folder that is not there yet keeps the sheet.
    func testANewNoteInAFolderNeverOpenedOpensTheFoldersAboveIt() async throws {
        let (workspace, _) = try makeWorkspace(files: ["Signals/Labs/Lab 1.md", "Signals/Week 1.md", "Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }

        XCTAssertFalse(workspace.beginNamingInFileTree(.note, in: try VaultPath("Signals/Missing")))
        XCTAssertTrue(workspace.beginNamingInFileTree(.note, in: try VaultPath("Signals/Labs")))
        // Signals, Labs, the field, Lab 1, Week 1, Root.
        try await waitUntil { outlineView.numberOfRows == 6 }
        XCTAssertTrue(outlineView.item(atRow: 2) is FileTreeNewItemRow)
        XCTAssertEqual(outlineView.level(forRow: 2), 2)
        _ = try typingEditor(in: outlineView)
    }

    /// Escape takes the row away and makes nothing.
    func testEscapeLeavesTheVaultAsItWas() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }

        XCTAssertTrue(workspace.beginNamingInFileTree(.note, in: .root))
        XCTAssertEqual(outlineView.numberOfRows, 2)
        let fieldEditor = try typingEditor(in: outlineView)
        fieldEditor.insertText("Draft", replacementRange: fieldEditor.selectedRange())
        fieldEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(outlineView.numberOfRows, 1)
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in !name.hasPrefix(".") }, ["Root.md"])
    }

    /// A second new item reuses the first one's cell, which shows only the new field: the first field stayed under it,
    /// its "Untitled" drawn through the typed name (seen in the app on 2026-11-28).
    func testASecondNewItemShowsOneField() async throws {
        let (workspace, _) = try makeWorkspace(files: ["Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }

        XCTAssertTrue(workspace.beginNamingInFileTree(.note, in: .root))
        try typingEditor(in: outlineView).doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertTrue(workspace.beginNamingInFileTree(.canvas, in: .root))
        let row = try XCTUnwrap((0..<outlineView.numberOfRows).first { row in outlineView.item(atRow: row) is FileTreeNewItemRow })
        let cell = try XCTUnwrap(outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileTreeCellView)
        XCTAssertEqual(cell.nameFieldCount, 1)
        try typingEditor(in: outlineView).doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(cell.nameFieldCount, 0)
    }

    /// A typed name left by a click elsewhere is kept, as in VSCodium, but the new note does not open: the click chose
    /// another row, whose item opens (seen in the app on 2026-11-28, where the new note opened over the note clicked).
    func testAClickElsewhereKeepsTheNameWithoutOpeningTheNewNote() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        let root = try VaultPath("Root.md")
        await workspace.open(root)
        XCTAssertEqual(workspace.selection, root)

        XCTAssertTrue(workspace.beginNamingInFileTree(.note, in: .root))
        let fieldEditor = try typingEditor(in: outlineView)
        fieldEditor.insertText("Click check", replacementRange: fieldEditor.selectedRange())
        outlineView.window?.makeFirstResponder(outlineView)
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Click check.md").path) }
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(workspace.selection, root, "The new note is made without taking the place of what the click opens.")
        try await waitUntil { outlineView.numberOfRows == 2 && !(outlineView.item(atRow: 1) is FileTreeNewItemRow) }
    }

    /// Rename turns the row's name into a field with the name selected; Return renames the file, and the row is a
    /// row again.
    func testARenameIsTypedInTheItemsRow() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Lecture.md", "Other.md"])
        // A move plans its link updates with the index.
        let indexFolder = try TemporaryVault.make(prefix: "TreeNamingIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        workspace.index = index
        workspace.hasCompletedIndexScan = true
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }

        workspace.requestRename(try VaultPath("Lecture.md"))
        XCTAssertNil(workspace.fileSheet, "No sheet: the row is the field.")
        let cell = try XCTUnwrap(outlineView.view(atColumn: 0, row: 0, makeIfNecessary: false) as? FileTreeCellView)
        XCTAssertTrue(cell.showsNameField)
        let fieldEditor = try typingEditor(in: outlineView)
        XCTAssertEqual(fieldEditor.string, "Lecture")
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 0, length: 7), "Typing replaces the whole name.")

        fieldEditor.insertText("Lecture 1", replacementRange: fieldEditor.selectedRange())
        fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertFalse(cell.showsNameField)
        try await waitUntil("“Lecture 1.md” on disk (notice: \(workspace.notice ?? "none"), error: \(workspace.errorMessage ?? "none"))") {
            FileManager.default.fileExists(atPath: vault.appendingPathComponent("Lecture 1.md").path)
        }
    }

    /// A PDF's rename types its name alone: its extension stays after the field, muted, where it is drawn (issue #270).
    func testAPDFsRenameShowsItsExtensionMutedAfterTheField() async throws {
        let (workspace, _) = try makeWorkspace(files: ["Handout.pdf", "Welcome.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }
        workspace.requestRename(try VaultPath("Handout.pdf"))
        let row = (0..<outlineView.numberOfRows).first { row in
            (outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileTreeCellView)?.showsNameField == true
        }
        let cell = try XCTUnwrap(row.flatMap { row in outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileTreeCellView })
        cell.layoutSubtreeIfNeeded()
        XCTAssertEqual(try typingEditor(in: outlineView).string, "Handout", "The name alone is typed.")
        let suffix = try XCTUnwrap(cell.shownNameFieldSuffix, "The extension shows after the field.")
        XCTAssertEqual(suffix.text, ".pdf")
        XCTAssertEqual(suffix.color, .secondaryLabelColor, "Muted, as the tree's extensions are.")
        let field = try XCTUnwrap(cell.subviews.first { subview in subview is FileTreeNameField })
        XCTAssertGreaterThanOrEqual(suffix.frame.minX, field.frame.maxX, "After the field.")
        XCTAssertLessThanOrEqual(suffix.frame.maxX, cell.bounds.maxX + 0.5, "Inside the row.")
        XCTAssertGreaterThan(suffix.frame.width, 10, "Wide enough to read: \(suffix.frame).")
        // Drawn: the extension's part of the row has the text's pixels.
        let picture = try XCTUnwrap(cell.bitmapImageRepForCachingDisplay(in: cell.bounds))
        cell.cacheDisplay(in: cell.bounds, to: picture)
        let background = picture.colorAt(x: 1, y: 1)
        var drawnPixels = 0
        let scale = CGFloat(picture.pixelsWide) / cell.bounds.width
        for x in Int(suffix.frame.minX * scale)..<Int(suffix.frame.maxX * scale) {
            for y in Int((cell.bounds.height - suffix.frame.maxY) * scale)..<Int((cell.bounds.height - suffix.frame.minY) * scale)
            where picture.colorAt(x: x, y: y) != background { drawnPixels += 1 }
        }
        XCTAssertGreaterThan(drawnPixels, 20, "The extension's text is drawn.")
    }

    /// A name another item of the folder has keeps the field open on Return, and renames nothing.
    func testReturnOnATakenNameKeepsTheField() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Lecture.md", "Other.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }

        workspace.requestRename(try VaultPath("Lecture.md"))
        let fieldEditor = try typingEditor(in: outlineView)
        fieldEditor.insertText("other", replacementRange: fieldEditor.selectedRange())
        fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let cell = try XCTUnwrap(outlineView.view(atColumn: 0, row: 0, makeIfNecessary: false) as? FileTreeCellView)
        XCTAssertTrue(cell.showsNameField)
        fieldEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertFalse(cell.showsNameField)
        await ManualClock.letResumedTasksRun()
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Lecture.md").path))
    }

    /// A listing that arrives while a name is typed waits: the field stays in its row, and the new file shows once the
    /// field is left.
    func testAListingWhileTypingKeepsTheField() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }

        XCTAssertTrue(workspace.beginNamingInFileTree(.base, in: .root))
        let fieldEditor = try typingEditor(in: outlineView)
        try Data("# Synced\n".utf8).write(to: vault.appendingPathComponent("Synced.md"))
        await workspace.listings.listAgain()
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(outlineView.numberOfRows, 2)
        XCTAssertIdentical(outlineView.window?.firstResponder, fieldEditor, "The field keeps the keyboard.")

        fieldEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await waitUntil { outlineView.numberOfRows == 2 && !(outlineView.item(atRow: 1) is FileTreeNewItemRow) }
    }

    /// New Note makes "Untitled" and opens it at once, then names it in its row with the name selected, so the note in
    /// front gives way to the new one while its name is typed (#409); Return renames it and it stays open.
    func testNewNoteOpensUntitledAtOnceAndNamesItInItsRow() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Lecture.md"])
        // A rename plans its link updates with the index.
        let indexFolder = try TemporaryVault.make(prefix: "TreeNamingIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        workspace.index = index
        workspace.hasCompletedIndexScan = true
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        await workspace.open(try VaultPath("Lecture.md"))

        XCTAssertNil(workspace.creationSheet(.note), "No sheet: the note is made at once.")
        let untitled = try VaultPath("Untitled.md")
        try await waitUntil { workspace.selection == untitled }
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Untitled.md")), Data())
        try await waitUntil { (outlineView.window?.firstResponder as? NSTextView)?.string == "Untitled" }
        let fieldEditor = try typingEditor(in: outlineView)
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 0, length: 8), "Typing replaces the whole name.")
        XCTAssertNil(workspace.fileSheet)

        fieldEditor.insertText("Week 2", replacementRange: fieldEditor.selectedRange())
        fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Week 2.md").path) }
        try await waitUntil { workspace.selection == (try? VaultPath("Week 2.md")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Untitled.md").path))
    }

    /// New Note on a folded folder's row: the note was made in the folder left folded, and no name could be typed.
    func testNewNoteInAFoldedFolderIsNamedInItsRow() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Course/Labs/Lab 1.md", "Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }

        XCTAssertNil(workspace.creationSheet(for: CreationRequest(kind: .note, directory: try VaultPath("Course/Labs"))))
        // Course, Labs, Lab 1, Untitled, Root.
        try await waitUntil { outlineView.numberOfRows == 5 }
        try await waitUntil { (outlineView.window?.firstResponder as? NSTextView)?.string == "Untitled" }
        _ = try typingEditor(in: outlineView)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Labs/Untitled.md").path))
        XCTAssertNil(workspace.fileSheet)
    }

    /// A folder renamed in its row gave the selection to the open note's row, so the next ⌘⌫ or Return acted on that note:
    /// one beside the folder, and one inside it, which goes with it.
    func testARenamedFolderStaysSelected() async throws {
        for openNote in ["Notes.md", "Course/Week 1.md"] {
            let (workspace, vault) = try makeWorkspace(files: ["Course/Week 1.md", "Notes.md"])
            let indexFolder = try TemporaryVault.make(prefix: "TreeNamingIndex", for: self).root
            let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
            _ = try await index.reconcile(root: vault)
            workspace.index = index
            workspace.hasCompletedIndexScan = true
            workspace.expandedFolders = [try VaultPath("Course")]
            await workspace.listings.listAgain()
            let outlineView = try await showSidebar(of: workspace)
            // Course, Week 1, Notes.
            try await waitUntil { outlineView.numberOfRows == 3 }
            await workspace.open(try VaultPath(openNote))
            let openNoteRow = openNote == "Notes.md" ? 2 : 1
            try await waitUntil { outlineView.selectedRow == openNoteRow }

            outlineView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            workspace.requestRename(try VaultPath("Course"))
            let fieldEditor = try typingEditor(in: outlineView)
            fieldEditor.insertText("Biology", replacementRange: fieldEditor.selectedRange())
            fieldEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            func shownNames() -> [String] {
                (0..<outlineView.numberOfRows).compactMap { row in (outlineView.item(atRow: row) as? FileTreeNode)?.path.name }
            }
            try await waitUntil { shownNames() == ["Biology", "Week 1.md", "Notes.md"] }
            await ManualClock.letResumedTasksRun()
            XCTAssertEqual(workspace.fileTreeKeyboardSelection.map(\.path.rawValue), ["Biology"], "\(openNote) is open.")
            XCTAssertEqual(outlineView.selectedRow, 0)

            // Renamed from elsewhere than its row, as Edit › Undo and the Rename sheet do, it stays selected too.
            await workspace.undoLastFileAction()
            try await waitUntil { shownNames() == ["Course", "Week 1.md", "Notes.md"] }
            await ManualClock.letResumedTasksRun()
            XCTAssertEqual(workspace.fileTreeKeyboardSelection.map(\.path.rawValue), ["Course"], "\(openNote) is open.")
        }
    }

    /// New Folder chosen from the menu while a canvas was being named dropped the canvas and its name.
    func testNamingAnotherItemKeepsTheNameTypedFirst() async throws {
        let (workspace, vault) = try makeWorkspace(files: ["Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        XCTAssertTrue(workspace.beginNamingInFileTree(.canvas, in: .root))
        let canvasEditor = try typingEditor(in: outlineView)
        canvasEditor.insertText("Plan", replacementRange: canvasEditor.selectedRange())

        workspace.requestNewFolder(in: .root)
        XCTAssertNil(workspace.fileSheet)
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Plan.canvas").path) }
        await ManualClock.letResumedTasksRun()
        let folderEditor = try typingEditor(in: outlineView)
        XCTAssertEqual(folderEditor.string, "")
        folderEditor.insertText("Course", replacementRange: folderEditor.selectedRange())
        folderEditor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course").path) }
    }

    /// Another vault opened while a name was typed, by a shortcut or a menu, which leave the keyboard in the field: the name
    /// goes to the item it was typed for, never to a file at the same path in the vault that opens.
    func testANameBeingTypedStaysInItsVaultWhenAnotherOpens() async throws {
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        let files = ["Lecture.md": "Text."]
        let vault = try TemporaryVault.make(prefix: "TreeNamingVault", files: files, for: self).root
        let otherVault = try TemporaryVault.make(prefix: "TreeNamingOtherVault", files: files, for: self).root
        try await workspace.openFolderAsVault(vault)
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        XCTAssertTrue(workspace.beginNamingInFileTree(.canvas, in: .root))
        let newItemEditor = try typingEditor(in: outlineView)
        newItemEditor.insertText("Plan", replacementRange: newItemEditor.selectedRange())

        try await workspace.openFolderAsVault(otherVault)

        func names(in vault: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in !name.hasPrefix(".") }.sorted()
        }
        XCTAssertEqual(try names(in: vault), ["Lecture.md", "Plan.canvas"], "The canvas is made as a click elsewhere makes it.")
        let otherOutlineView = try await shownOutlineView(besides: outlineView)
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(try names(in: otherVault), ["Lecture.md"])

        workspace.requestRename(try VaultPath("Lecture.md"))
        let renameEditor = try typingEditor(in: otherOutlineView)
        renameEditor.insertText("Lecture 1", replacementRange: renameEditor.selectedRange())
        try await workspace.openFolderAsVault(vault)
        _ = try await shownOutlineView(besides: otherOutlineView)
        // The rename reaches the disk in its own time, which a busy Mac stretches past a few turns.
        try await waitUntil("the file has its new name") { try names(in: otherVault) == ["Lecture 1.md"] }
        XCTAssertEqual(try names(in: vault), ["Lecture.md", "Plan.canvas"], "The file of the same name keeps its own.")
    }

    /// Without a tree on screen, New Note makes and opens "Untitled" and puts the cursor in its text; no sheet asks for a name.
    func testNewNoteWithoutATreeOpensUntitledWithTheCursorInItsText() async throws {
        let (workspace, _) = try makeWorkspace(files: ["Lecture.md"])
        await workspace.listings.listAgain()
        XCTAssertNil(workspace.creationSheet(.note))
        try await waitUntil { workspace.markdownSession?.startsEditingWhenShown == true }
        XCTAssertEqual(workspace.selection, try VaultPath("Untitled.md"))
        XCTAssertNil(workspace.fileSheet)
    }

    /// With no tree on screen, Rename and New Folder ask in their sheets, and a notebook always does.
    func testTheSheetsStandInWithoutATree() throws {
        let (workspace, _) = try makeWorkspace(files: ["Lecture.md"])
        workspace.requestRename(try VaultPath("Lecture.md"))
        XCTAssertEqual(workspace.fileSheet?.id, "rename|Lecture.md")
        workspace.requestNewFolder(in: .root)
        XCTAssertEqual(workspace.fileSheet?.id, "folder|")
        XCTAssertFalse(workspace.beginNamingInFileTree(.note, in: nil))
    }

    func testANotebookKeepsItsSheetBesideATree() async throws {
        let (workspace, _) = try makeWorkspace(files: ["Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        XCTAssertFalse(workspace.beginNamingInFileTree(.notebook, in: nil))
        XCTAssertEqual(outlineView.numberOfRows, 1)
    }

    // MARK: Helpers

    /// The field editor the name is typed in, which has the window's keyboard.
    private func typingEditor(in outlineView: NSOutlineView) throws -> NSTextView {
        let fieldEditor = try XCTUnwrap(outlineView.window?.firstResponder as? NSTextView)
        XCTAssertTrue(fieldEditor.delegate.map { delegate in delegate as AnyObject } is FileTreeNameField)
        return fieldEditor
    }

    private func makeWorkspace(files: [String]) throws -> (WorkspaceModel, URL) {
        let vault = try TemporaryVault.make(prefix: "TreeNamingVault", for: self).root
        for file in files {
            let location = vault.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("# \(file)\n".utf8).write(to: location)
        }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        return (workspace, vault)
    }

    private func showSidebar(of workspace: WorkspaceModel) async throws -> NSOutlineView {
        let sidebar = VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NavigationStack { sidebar })
        window.showInvisibly()
        windows.append(window)
        var outlineView: NSOutlineView?
        try await waitUntil {
            outlineView = Self.firstOutlineView(in: window.contentView)
            return outlineView != nil
        }
        return try XCTUnwrap(outlineView)
    }

    /// The tree of the vault that opened, in place of `earlierOutlineView`, once it lists its files.
    private func shownOutlineView(besides earlierOutlineView: NSOutlineView) async throws -> NSOutlineView {
        var outlineView: NSOutlineView?
        try await waitUntil("the other vault's files show") {
            outlineView = Self.firstOutlineView(in: self.windows.last?.contentView)
            return outlineView.map { shown in shown !== earlierOutlineView && shown.numberOfRows > 0 } ?? false
        }
        return try XCTUnwrap(outlineView)
    }

    private static func firstOutlineView(in view: NSView?) -> NSOutlineView? {
        guard let view else { return nil }
        if let outlineView = view as? NSOutlineView { return outlineView }
        for subview in view.subviews {
            if let outlineView = firstOutlineView(in: subview) { return outlineView }
        }
        return nil
    }
}
#endif
