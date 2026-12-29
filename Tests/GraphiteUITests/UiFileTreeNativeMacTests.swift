/**
 * File: UiFileTreeNativeMacTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The Mac's file tree (AppKit outline view): many root files at once, folding, dragging and dropping
 *              (notebooks and ZIP archives from the Finder included, the file itself to other apps), each row's menu,
 *              Reveal in Finder included, and a cut-off name in full on hover.
 *
 * Authors: Bahey Shalash, Félix Chevalier
 * Version: 0.11
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteFixtures
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// The Mac's file tree is AppKit's outline view (`MacFileTree`): a vault's root lists at once
/// however many files it holds, folders fold as in Obsidian, rows drag into notes and folders,
/// and each row has the sidebar's menu.
@MainActor
final class UiFileTreeNativeMacTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    /// The outline view asks for the rows it shows, not for every row: SwiftUI's list made a
    /// view for each of the 24,712 files at the real vault's root, and the main thread
    /// stayed busy 7 to 10 s after the vault opened.
    func testTwentyFiveThousandRootFilesShowAtOnce() async throws {
        let workspace = try makeWorkspace(files: [])
        workspace.listings.adoptRoot(try (0..<25_000).map { fileIndex in
            VaultEntry(path: try VaultPath(String(format: "Note %05d.md", fileIndex)), isDirectory: false, size: 10, modified: .now)
        }, listedAt: nil)
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 25_000 }
        outlineView.layoutSubtreeIfNeeded()
        XCTAssertTrue(outlineView is FileTreeOutlineView, "The Mac's tree is the native outline view")
        // Counted, not timed: the outline view makes a view for each row in sight, a few dozen of a 700-point sidebar, and none
        // for the other thousands.
        let rowViewCount = outlineView.subviews.filter { subview in subview is NSTableRowView }.count
        XCTAssertGreaterThan(rowViewCount, 0)
        XCTAssertLessThan(rowViewCount, 100, "\(rowViewCount) row views for 25,000 files: only the rows shown have one.")
    }

    /// A note's name reads first; its extension follows, muted, where Settings shows extensions.
    func testAFilesExtensionIsMutedAfterItsName() async throws {
        let workspace = try makeWorkspace(files: ["Lecture.md"])
        await workspace.listings.listAgain()
        workspace.preferences.showsFileExtensions = true
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        let cell = try XCTUnwrap(outlineView.view(atColumn: 0, row: 0, makeIfNecessary: true) as? FileTreeCellView)
        let title = cell.drawnTitle
        XCTAssertEqual(title.string, "Lecture.md")
        XCTAssertEqual(title.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .labelColor)
        XCTAssertEqual(title.attribute(.foregroundColor, at: 8, effectiveRange: nil) as? NSColor, .secondaryLabelColor)
        cell.frame.size.width = 40
        cell.layoutSubtreeIfNeeded()
        XCTAssertEqual(cell.cutOffTitleToolTip, "Lecture.md", "A name the row's width cuts off shows in full on hover.")
        cell.frame.size.width = 400
        cell.layoutSubtreeIfNeeded()
        XCTAssertNil(cell.cutOffTitleToolTip, "A name shown in full has no tooltip.")
    }

    /// Folding and unfolding a folder in the tree is remembered for the vault, as when the
    /// sidebar's list did it.
    func testAFolderFoldedInTheTreeIsRemembered() async throws {
        let workspace = try makeWorkspace(files: ["Course/Week 1.md", "Course/Week 2.md", "Root.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }
        let course = try XCTUnwrap(outlineView.item(atRow: 0))
        outlineView.expandItem(course)
        XCTAssertTrue(workspace.expandedFolders.contains(try VaultPath("Course")))
        try await waitUntil { outlineView.numberOfRows == 4 }
        outlineView.collapseItem(course)
        XCTAssertFalse(workspace.expandedFolders.contains(try VaultPath("Course")))
        XCTAssertEqual(outlineView.numberOfRows, 2)
    }

    /// HUNT-037: a refresh that finds the root as it was reloads no row, and a change named in
    /// one folder lists only that folder.
    func testARefreshOfAnUnchangedRootReloadsNoRowAndAChangeListsOnlyItsFolder() async throws {
        let workspace = try makeWorkspace(files: ["Course/Week 1.md", "Other/Old.md", "Root.md"])
        await workspace.listings.listAgain()
        let store = try XCTUnwrap(workspace.store)
        let course = try VaultPath("Course"), other = try VaultPath("Other")
        workspace.expandedFolders.formUnion([course, other])
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 5 }
        let fileTree = try XCTUnwrap(outlineView as? FileTreeOutlineView)
        let reloadsBefore = fileTree.fullReloadCount

        await workspace.listings.listAgain()
        await ManualClock.letResumedTasksRun()
        XCTAssertEqual(fileTree.fullReloadCount, reloadsBefore, "Every refresh used to reload all rows, 24,712 at the real vault's root.")

        // Listed anew by name: a change in Course lists Course and nothing else.
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        try Data("new".utf8).write(to: vault.appendingPathComponent("Course/Week 2.md"))
        let listingsBefore = store.directoryListingCount
        await workspace.listings.refresh(changedItems: [try VaultPath("Course/Week 2.md")], foldersToListAgain: [course])
        try await waitUntil { outlineView.numberOfRows == 6 }
        XCTAssertEqual(store.directoryListingCount, listingsBefore + 1)
        XCTAssertEqual(fileTree.fullReloadCount, reloadsBefore)
    }

    /// A row dragged into a note becomes a link to it: the editor reads the same item.
    func testARowDraggedFromTheTreeIsAVaultItemForTheEditor() async throws {
        let workspace = try makeWorkspace(files: ["Lecture.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let writer = try XCTUnwrap(controller.outlineView(outlineView, pasteboardWriterForItem: try XCTUnwrap(outlineView.item(atRow: 0))))
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("FileTreeDrag-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([writer])
        XCTAssertEqual(MacPastedAttachment.attachments(on: pasteboard), [.vaultItem(try VaultPath("Lecture.md"))])
        // Finder, Mail and other apps take the file itself.
        let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(fileURLs?.map(\.lastPathComponent), ["Lecture.md"])
    }

    /// A drop on a folder moves into it; on a file, into that file's folder; outside any row,
    /// to the vault's root. An item never moves into its own folder, or into itself.
    func testDropsMoveIntoTheFolderTheyLandIn() async throws {
        let workspace = try makeWorkspace(files: ["Course/Week 1.md", "Inbox.md", "Archive/Old.md"])
        // Moving updates links through the index, which must have read the vault.
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        let index = try VaultIndex(databaseURL: vault.deletingLastPathComponent().appendingPathComponent("NativeTreeIndex-\(UUID().uuidString).sqlite"))
        _ = try await index.reconcile(root: vault)
        workspace.index = index
        workspace.hasCompletedIndexScan = true
        await workspace.listings.listAgain()
        workspace.expandedFolders.insert(try VaultPath("Course"))
        let outlineView = try await showSidebar(of: workspace)
        // Archive, Course, Week 1.md, Inbox.md.
        try await waitUntil { outlineView.numberOfRows == 4 }
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let archive = try XCTUnwrap(outlineView.item(atRow: 0))
        let weekOne = try XCTUnwrap(outlineView.item(atRow: 2))

        // Inbox.md dropped on Week 1.md lands in Course.
        let inboxDrag = try FakeDraggingInfo(paths: ["Inbox.md"])
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: inboxDrag, proposedItem: weekOne, proposedChildIndex: NSOutlineViewDropOnItemIndex), .move)
        XCTAssertTrue(controller.outlineView(outlineView, acceptDrop: inboxDrag, item: weekOne, childIndex: NSOutlineViewDropOnItemIndex))
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Inbox.md").path) }

        // Archive is refused on itself, and Old.md in its own folder.
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: try FakeDraggingInfo(paths: ["Archive"]), proposedItem: archive, proposedChildIndex: NSOutlineViewDropOnItemIndex), [])
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: try FakeDraggingInfo(paths: ["Archive/Old.md"]), proposedItem: archive, proposedChildIndex: NSOutlineViewDropOnItemIndex), [])

        // Week 1.md dropped outside the rows goes to the root.
        let weekDrag = try FakeDraggingInfo(paths: ["Course/Week 1.md"])
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: weekDrag, proposedItem: nil, proposedChildIndex: 0), .move)
        XCTAssertTrue(controller.outlineView(outlineView, acceptDrop: weekDrag, item: nil, childIndex: 0))
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Week 1.md").path) }
    }

    /// A file dragged from the Finder is copied into the folder it lands in, never moved
    /// out of its own folder; a drag of a web address is refused.
    func testAFileFromTheFinderIsCopiedIntoTheFolderItLandsIn() async throws {
        let workspace = try makeWorkspace(files: ["Course/Week 1.md", "Inbox.md"])
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let course = try XCTUnwrap(outlineView.item(atRow: 0))
        let outsideFolder = try TemporaryVault.make(prefix: "FinderFiles", for: self).root
        let photo = outsideFolder.appendingPathComponent("Board.png")
        try Data("png".utf8).write(to: photo)

        let finderDrag = FakeDraggingInfo(fileLocations: [photo])
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: finderDrag, proposedItem: course, proposedChildIndex: NSOutlineViewDropOnItemIndex), .copy)
        XCTAssertTrue(controller.outlineView(outlineView, acceptDrop: finderDrag, item: course, childIndex: NSOutlineViewDropOnItemIndex))
        try await waitUntil { FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Board.png").path) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: photo.path), "The Finder's file is copied, never moved.")

        let webDrag = FakeDraggingInfo(webAddress: try XCTUnwrap(URL(string: "https://example.com")))
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: webDrag, proposedItem: course, proposedChildIndex: NSOutlineViewDropOnItemIndex), [])
    }

    /// A Goodnotes notebook dragged from the Finder onto a folder of the file list is converted into that folder, as
    /// one dropped on the library is: the drop reaches the notebook import through the importers by file type.
    func testANotebookFromTheFinderIsConvertedIntoTheFolderItLandsIn() async throws {
        let workspace = try makeWorkspace(files: ["Course/Week 1.md", "Inbox.md"])
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let course = try XCTUnwrap(outlineView.item(atRow: 0))
        let notebook = FixtureFolders.syntheticNotebooks.appendingPathComponent("Synthetic text boxes.goodnotes")

        let finderDrag = FakeDraggingInfo(fileLocations: [notebook])
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: finderDrag, proposedItem: course, proposedChildIndex: NSOutlineViewDropOnItemIndex), .copy)
        XCTAssertTrue(controller.outlineView(outlineView, acceptDrop: finderDrag, item: course, childIndex: NSOutlineViewDropOnItemIndex))
        try await waitUntil("the notebook import has ended", timeoutSeconds: 30) {
            if case .finished = workspace.notebookImport?.state { true } else { false }
        }
        let pdf = vault.appendingPathComponent("Course/Synthetic text boxes.pdf")
        XCTAssertEqual(PDFDocument(url: pdf)?.page(at: 0).map(PDFPageManager.textBoxes(on:))?.count, 4, "Converted, its text boxes and all.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Synthetic text boxes.goodnotes").path),
                       "Not copied as the file it is.")
        workspace.endNotebookImport()
    }

    /// A ZIP from the Finder, here a Goodnotes export of two notebooks, is unpacked where it lands, as Import unpacks it.
    func testAZipFromTheFinderIsUnpackedAndItsNotebooksConvertedInTheFolderItLandsIn() async throws {
        let workspace = try makeWorkspace(files: ["Course/Week 1.md", "Inbox.md"])
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let course = try XCTUnwrap(outlineView.item(atRow: 0))
        let notebooks = FixtureFolders.syntheticNotebooks
        let archive = try TemporaryVault.make(prefix: "FinderArchive", for: self).root.appendingPathComponent("Export.zip")
        try StoredZipArchive.write([
            ("Synthetic lecture.goodnotes", try Data(contentsOf: notebooks.appendingPathComponent("Synthetic lecture.goodnotes"))),
            ("Typed/Synthetic typed note.note", try Data(contentsOf: notebooks.appendingPathComponent("Synthetic typed note.note"))),
        ], to: archive)

        let finderDrag = FakeDraggingInfo(fileLocations: [archive])
        XCTAssertEqual(controller.outlineView(outlineView, validateDrop: finderDrag, proposedItem: course, proposedChildIndex: NSOutlineViewDropOnItemIndex), .copy)
        XCTAssertTrue(controller.outlineView(outlineView, acceptDrop: finderDrag, item: course, childIndex: NSOutlineViewDropOnItemIndex))
        try await waitUntil("the notebook import has ended", timeoutSeconds: 60) {
            if case .finished = workspace.notebookImport?.state { true } else { false }
        }
        XCTAssertEqual(PDFDocument(url: vault.appendingPathComponent("Course/Export/Synthetic lecture.pdf"))?.pageCount, 3)
        XCTAssertEqual(PDFDocument(url: vault.appendingPathComponent("Course/Export/Typed/Synthetic typed note.pdf"))?.pageCount, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Export.zip").path), "Not copied as the ZIP it is.")
        workspace.endNotebookImport()
    }

    /// A row's menu is the sidebar's: the iPad's rows show it as their context menu.
    func testARowsMenuIsTheSidebarsMenuForThatFile() async throws {
        let workspace = try makeWorkspace(files: ["Course/Week 1.md", "Inbox.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 2 }
        let controller = try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller)
        let fileMenu = try XCTUnwrap(controller.menu(forRow: 1))
        fileMenu.update()
        let fileTitles = fileMenu.items.map(\.title)
        for title in ["Open in New Tab", "Rename…", "Move to…", "Copy Vault Path", "Reveal in Finder", "Move to Trash"] {
            XCTAssertTrue(fileTitles.contains(title), "\(title) in \(fileTitles)")
        }
        XCTAssertEqual(fileMenu.items.first { item in item.title == "Reveal in Finder" }?.isEnabled, true)
        let folderMenu = try XCTUnwrap(controller.menu(forRow: 0))
        folderMenu.update()
        let folderTitles = folderMenu.items.map(\.title)
        for title in ["New Note", "Reveal in Finder"] {
            XCTAssertTrue(folderTitles.contains(title), "\(title) in \(folderTitles)")
        }
    }

    /// The space below the last row stands for the vault's own folder.
    func testTheSpaceBelowTheRowsHasAMenuThatMakesItemsInTheVaultsFolder() async throws {
        let workspace = try makeWorkspace(files: ["Inbox.md"])
        await workspace.listings.listAgain()
        let outlineView = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 1 }
        let window = try XCTUnwrap(outlineView.window), rowFrame = outlineView.rect(ofRow: 0)
        let place = outlineView.convert(CGPoint(x: rowFrame.midX, y: rowFrame.maxY + 40), to: nil)
        let rightClick = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: place, modifierFlags: [], timestamp: 0,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(outlineView.menu(for: rightClick))
        menu.update()
        XCTAssertEqual(menu.items.map(\.title), ["New Note", "New Notebook", "New Base", "New Canvas", "New Folder"])
        menu.performActionForItem(at: 4)
        try await waitUntil("a row in which the new folder is named") { outlineView.numberOfRows == 2 }
    }

    // MARK: Helpers

    private func makeWorkspace(files: [String]) throws -> WorkspaceModel {
        let vault = try TemporaryVault.make(prefix: "NativeTreeVault", for: self).root
        for file in files {
            let location = vault.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("# \(file)\n".utf8).write(to: location)
        }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        return workspace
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

    private static func firstOutlineView(in view: NSView?) -> NSOutlineView? {
        guard let view else { return nil }
        if let outlineView = view as? NSOutlineView { return outlineView }
        for subview in view.subviews {
            if let outlineView = firstOutlineView(in: subview) { return outlineView }
        }
        return nil
    }
}

/// A drag carrying vault items, as the tree's own rows write them, or files or an address from another app.
@MainActor
private final class FakeDraggingInfo: NSObject, @MainActor NSDraggingInfo {
    let draggingPasteboard: NSPasteboard

    init(paths: [String]) throws {
        draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("FileTreeDrop-\(UUID().uuidString)"))
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(try paths.map { path in
            let item = NSPasteboardItem()
            item.setData(try JSONEncoder().encode(VaultItemTransfer(path: path)), forType: FileTreeController.vaultItemType)
            return item
        })
    }

    /// A drag of files from the Finder, which carries their addresses.
    init(fileLocations: [URL]) {
        draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("FileTreeDrop-\(UUID().uuidString)"))
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(fileLocations.map { location in location as NSURL })
    }

    /// A drag of a web address, from Safari's address bar.
    init(webAddress: URL) {
        draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("FileTreeDrop-\(UUID().uuidString)"))
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects([webAddress as NSURL])
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .move }
    var draggingLocation: NSPoint { .zero }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
#endif
