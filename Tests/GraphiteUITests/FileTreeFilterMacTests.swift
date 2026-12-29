/**
 * File: FileTreeFilterMacTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The Files panel's filter on the Mac's outline: typing part of a folder's name shows that folder, the
 *              folders above matches expanded and the match marked, clearing brings the tree's expanded folders back
 *              with the folder chosen while filtering, the sidebar's search stays as it was, a folder search result
 *              reveals its folder, the command that puts the cursor in the field, and the rows after each letter,
 *              whose folders stay open.
 *
 * Authors: Bahey Shalash
 * Version: 0.8
 * Date: 29/12/2026
 */

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class FileTreeFilterMacTests: XCTestCase {
    private var windows: [NSWindow] = []
    private var device: IsolatedWorkspaceDevice!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    override func tearDown() async throws {
        for window in windows { window.close() }
        windows = []
        try await super.tearDown()
    }

    private static let files = ["Batikha-hour/Steak.md", "Courses/Week 1.md", "Courses/Week 2.md", "Deep/Inner/Batikha notes.md", "Root.md"]

    private func indexedWorkspace(files: [String] = files) async throws -> WorkspaceModel {
        let vault = try TemporaryVault.make(prefix: "FileTreeFilterVault", for: self).root.resolvingSymlinksInPath()
        for file in files {
            let location = vault.appendingPathComponent(file)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("# \(file)\nsteak\n".utf8).write(to: location)
        }
        let indexFolder = try TemporaryVault.make(prefix: "FileTreeFilterIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = device.makeWorkspace()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        workspace.hasCompletedIndexScan = true
        await workspace.listings.listAgain()
        return workspace
    }

    /// The iPad's and the iPhone's list keeps what a folder last listed, which is not read again while the folder is closed or
    /// the tree is filtered: the matches held a deleted file, and a renamed one under both names.
    func testAFileDeletedOrRenamedSinceItsFolderWasListedLeavesTheMatches() async throws {
        let workspace = try await indexedWorkspace()
        let store = try XCTUnwrap(workspace.store), index = try XCTUnwrap(workspace.index)
        let contents = workspace.fileTreeContents, courses = try VaultPath("Courses")
        try FileManager.default.createDirectory(at: store.root.appendingPathComponent("Courses/Weekly plans"), withIntermediateDirectories: true)
        contents.apply(rootEntries: workspace.listings.rootEntries, expandedFolders: [courses])
        contents.setChildren(try await store.children(of: courses), of: courses)
        try FileManager.default.removeItem(at: store.root.appendingPathComponent("Courses/Week 1.md"))
        try FileManager.default.moveItem(at: store.root.appendingPathComponent("Courses/Week 2.md"),
                                         to: store.root.appendingPathComponent("Courses/week 2.md"))
        _ = try await index.reconcile(root: store.root)

        contents.filter.text = "week"
        await contents.filter.loadNameIndex(fileEntries: { try await index.fileEntries() }, listedEntries: workspace.listings.rootEntries + contents.listedEntries,
                                            vaultRoot: store.root, sortOrder: .alphabetical)

        XCTAssertEqual(contents.filter.rows.map(\.entry.path.rawValue), ["Courses", "Courses/Weekly plans", "Courses/week 2.md"],
                       "An empty folder the index has no file in is found; a file gone is not.")
    }

    private func showSidebar(of workspace: WorkspaceModel) async throws -> (window: NSWindow, outlineView: NSOutlineView) {
        let sidebar = VaultSidebar(workspace: workspace, creation: .constant(nil), showsSettings: .constant(false), showsVaultManager: .constant(false))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NavigationStack { sidebar })
        window.showInvisibly()
        windows.append(window)
        var outlineView: NSOutlineView?
        try await waitUntil {
            outlineView = Self.firstView(of: NSOutlineView.self, in: window.contentView)
            return outlineView != nil
        }
        return (window, try XCTUnwrap(outlineView))
    }

    private static func firstView<View: NSView>(of type: View.Type, in view: NSView?, matching matches: (View) -> Bool = { _ in true }) -> View? {
        guard let view else { return nil }
        if let found = view as? View, matches(found) { return found }
        for subview in view.subviews {
            if let found = firstView(of: type, in: subview, matching: matches) { return found }
        }
        return nil
    }

    private func filterField(in window: NSWindow) -> NSTextField? {
        Self.firstView(of: NSTextField.self, in: window.contentView) { field in field.placeholderString == "Filter" && field.isEditable }
    }

    /// The rows the outline shows, each indented by its depth.
    private func shownRows(of outlineView: NSOutlineView) -> [String] {
        (0..<outlineView.numberOfRows).compactMap { row in
            (outlineView.item(atRow: row) as? FileTreeNode).map { node in String(repeating: "  ", count: outlineView.level(forRow: row)) + node.path.name }
        }
    }

    private func shownNodes(of outlineView: NSOutlineView) -> [String: FileTreeNode] {
        let nodes = (0..<outlineView.numberOfRows).compactMap { row in outlineView.item(atRow: row) as? FileTreeNode }
        return Dictionary(uniqueKeysWithValues: nodes.map { node in (node.path.rawValue, node) })
    }

    private func node(named path: String, in outlineView: NSOutlineView) throws -> FileTreeNode {
        let node = (0..<outlineView.numberOfRows).lazy.compactMap { row in outlineView.item(atRow: row) as? FileTreeNode }.first { node in node.path.rawValue == path }
        return try XCTUnwrap(node, "\(path) is shown")
    }

    func testTypingPartOfAFolderNameShowsItAndClearingBringsBackTheExpandedFoldersWithTheChosenOne() async throws {
        let workspace = try await indexedWorkspace()
        let courses = try VaultPath("Courses")
        workspace.expandedFolders = [courses]
        let (window, outlineView) = try await showSidebar(of: workspace)
        try await waitUntil { self.shownRows(of: outlineView) == ["Batikha-hour", "Courses", "  Week 1.md", "  Week 2.md", "Deep", "Root.md"] }

        // Typed into the field itself, as a person types.
        let field = try XCTUnwrap(filterField(in: window), "The Files panel has a filter field of its own")
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("bati", replacementRange: editor.selectedRange())
        let filter = workspace.fileTreeContents.filter
        try await waitUntil { filter.text == "bati" }
        try await waitUntil { self.shownRows(of: outlineView) == ["Batikha-hour", "Deep", "  Inner", "    Batikha notes.md"] }
        let batikha = try node(named: "Batikha-hour", in: outlineView)
        XCTAssertFalse(outlineView.isItemExpanded(batikha), "A matching folder stays collapsed")
        XCTAssertTrue(outlineView.isExpandable(batikha))
        let cell = try XCTUnwrap(outlineView.view(atColumn: 0, row: 0, makeIfNecessary: true) as? FileTreeCellView)
        XCTAssertNotNil(cell.drawnTitle.attribute(.backgroundColor, at: 0, effectiveRange: nil), "The matched part of the name is marked")
        XCTAssertNil(cell.drawnTitle.attribute(.backgroundColor, at: 5, effectiveRange: nil))
        XCTAssertEqual(workspace.expandedFolders, [courses], "The tree's own expanded folders are left as they were")

        // Choosing the folder expands it with its whole content.
        outlineView.expandItem(batikha)
        try await waitUntil { self.shownRows(of: outlineView).prefix(2) == ["Batikha-hour", "  Steak.md"] }
        XCTAssertEqual(workspace.expandedFolders, [courses])

        // Escape empties the field; the tree comes back with its folders, and the folder chosen stays expanded and in sight.
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                    context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        window.sendEvent(escape)
        try await waitUntil { filter.text.isEmpty }
        try await waitUntil {
            self.shownRows(of: outlineView) == ["Batikha-hour", "  Steak.md", "Courses", "  Week 1.md", "  Week 2.md", "Deep", "Root.md"]
        }
        XCTAssertEqual(workspace.expandedFolders, [courses, try VaultPath("Batikha-hour")])
        try await waitUntil { outlineView.selectedRow == 0 }
    }

    func testArrowKeysMoveThroughTheFilteredRowsAndOpenFiles() async throws {
        let workspace = try await indexedWorkspace()
        let (window, outlineView) = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 4 }
        let filter = workspace.fileTreeContents.filter
        filter.text = "week"
        try await waitUntil { self.shownRows(of: outlineView) == ["Courses", "  Week 1.md", "  Week 2.md"] }
        // Down arrow moves to the next row and opens its file, as it does in the tree.
        outlineView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        try await waitUntil { workspace.selection?.rawValue == "Courses/Week 1.md" }
        XCTAssertTrue(window.makeFirstResponder(outlineView))
        let downArrow = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function], timestamp: 0,
                                                       windowNumber: window.windowNumber, context: nil, characters: "\u{F701}",
                                                       charactersIgnoringModifiers: "\u{F701}", isARepeat: false, keyCode: 125))
        outlineView.keyDown(with: downArrow)
        try await waitUntil { workspace.selection?.rawValue == "Courses/Week 2.md" }
        XCTAssertEqual(self.shownRows(of: outlineView), ["Courses", "  Week 1.md", "  Week 2.md"], "Opening a file keeps the filter")

        // Emptied, the tree comes back as it was. The clear button itself is checked on the iPad, where SwiftUI's
        // controls are found as VoiceOver finds them.
        filter.clear()
        try await waitUntil { outlineView.numberOfRows == 4 }
    }

    func testTheSidebarsSearchIsUnchangedByTheFilter() async throws {
        let workspace = try await indexedWorkspace()
        let (window, outlineView) = try await showSidebar(of: workspace)
        try await waitUntil { outlineView.numberOfRows == 4 }
        workspace.fileTreeContents.filter.text = "bati"
        workspace.sidebarSearch.query = "steak"
        await workspace.search()
        XCTAssertEqual(Set(workspace.sidebarSearch.results.map(\.path.rawValue)), Set(Self.files), "Full-text results, every note mentioning steak")
        XCTAssertTrue(workspace.sidebarSearch.results.allSatisfy { result in result.kind == .file }, "No folder without folder:")
        try await waitUntil { self.filterField(in: window) == nil }
        workspace.sidebarSearch.query = ""
        try await waitUntil { self.filterField(in: window) != nil }
    }

    func testAFolderSearchResultRevealsItsFolderExpandedAndSelected() async throws {
        let workspace = try await indexedWorkspace()
        workspace.sidebarSearch.query = "folder:bati steak"
        await workspace.search()
        XCTAssertEqual(workspace.sidebarSearch.results.first.map { result in [result.path.rawValue, "\(result.kind)"] }, ["Batikha-hour", "folder"])
        XCTAssertEqual(workspace.sidebarSearch.results.filter { result in result.kind == .file }.map(\.path.rawValue), ["Batikha-hour/Steak.md"],
                       "Notes narrowed to those inside a matching folder")
        workspace.revealFolder(try VaultPath("Batikha-hour"))
        XCTAssertEqual(workspace.sidebarSearch.query, "", "Choosing a folder clears the search")
        let (_, outlineView) = try await showSidebar(of: workspace)
        XCTAssertTrue(workspace.expandedFolders.contains(try VaultPath("Batikha-hour")))
        try await waitUntil { (outlineView.item(atRow: outlineView.selectedRow) as? FileTreeNode)?.path.rawValue == "Batikha-hour" }
        XCTAssertTrue(outlineView.isItemExpanded(try node(named: "Batikha-hour", in: outlineView)))
    }

    /// The sidebar's list scrolls under its top bar, so its clip view starts above the list's first row. A folder revealed near
    /// the top was scrolled to an origin of 0, half under the Filter field (seen in the Mac app, 2026-11-19); it is now
    /// wholly below the bar.
    func testARevealedFolderNearTheTopIsNotHiddenUnderTheTopBar() async throws {
        // A list longer than the view, as a vault's is: one that fits never scrolls.
        let workspace = try await indexedWorkspace(files: Self.files + (1...40).map { number in "Z note \(number).md" })
        let (_, outlineView) = try await showSidebar(of: workspace)
        let scrollView = try XCTUnwrap(outlineView.enclosingScrollView)
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 60, left: 0, bottom: 0, right: 0)
        workspace.revealFolder(try VaultPath("Batikha-hour"))
        try await waitUntil { (outlineView.item(atRow: outlineView.selectedRow) as? FileTreeNode)?.path.rawValue == "Batikha-hour" }
        let clipView = scrollView.contentView
        let rowFrame = outlineView.rect(ofRow: outlineView.selectedRow)
        let visibleTop = clipView.bounds.minY + clipView.contentInsets.top
        XCTAssertGreaterThanOrEqual(rowFrame.minY, visibleTop - 0.5, "The revealed row starts below the top bar")
        XCTAssertLessThanOrEqual(rowFrame.maxY, clipView.bounds.maxY + 0.5, "and ends above the list's bottom")
    }

    /// The outline makes rows only for what it shows, so a keystroke in a 30,000-file vault redraws in a moment even when
    /// a third of the files match and all 300 folders open (measured on the Mac's debug build).
    func testThirtyThousandFilesFilterInTheOutlineQuickly() throws {
        let (controller, outlineView) = try showTreeAlone()
        let entries = try (0..<30_000).map { fileIndex in
            VaultEntry(path: try VaultPath(String(format: "Course %03d/Lecture %05d.md", fileIndex % 300, fileIndex)), isDirectory: false, size: 1, modified: .now)
        }
        let nameIndex = FileTreeNameIndex(entries: entries, sortOrder: .alphabetical)
        let clock = ContinuousClock()
        var report: [String] = []
        for (query, expectedRows) in [("lecture 29999", 2), ("lecture 1", 10_300), ("course 01", 10), ("nothing", 0)] {
            let result = try XCTUnwrap(nameIndex.filter(query))
            let elapsed = clock.measure {
                controller.showFilter(FilteredFileTree.Filter(isFiltering: true, result: result, expandedFolders: result.foldersAboveMatches))
                outlineView.layoutSubtreeIfNeeded()
            }
            XCTAssertEqual(outlineView.numberOfRows, expectedRows, query)
            report.append("\(query): \(outlineView.numberOfRows) rows in \(elapsed)")
            XCTAssertLessThan(elapsed, .milliseconds(500), report.joined(separator: "; "))
        }
        print("FileTreeFilterMacTests outline: " + report.joined(separator: "; "))
    }

    /// The outline view knows an open folder by its node, so a letter that keeps a folder's row keeps the folder open and
    /// places no row again; the rows are the filter's own after each letter, longer or shorter.
    func testEachLetterShowsItsRowsAndKeepsTheFoldersOpen() throws {
        let (controller, outlineView) = try showTreeAlone()
        let nameIndex = FileTreeNameIndex(entries: try ["Course 1/Lab.md", "Course 1/Lecture 1.md", "Course 1/Lecture 12.md", "Course 2/Lecture 2.md",
                                                        "Labs/Inner/Lecture 3.md", "Labs/Plan.md"].map { path in
            VaultEntry(path: try VaultPath(path), isDirectory: false, size: 1, modified: .distantPast)
        }, sortOrder: .alphabetical)
        var nodesShown: [String: FileTreeNode] = [:]
        for text in ["l", "le", "lecture", "lecture 1", "lecture 12", "lecture 1", "lec", "xq", "l", "lab", "course", "lecture"] {
            let result = try XCTUnwrap(nameIndex.filter(text))
            controller.showFilter(FilteredFileTree.Filter(isFiltering: true, result: result, expandedFolders: result.foldersAboveMatches))
            outlineView.layoutSubtreeIfNeeded()
            XCTAssertEqual(shownRows(of: outlineView), result.rows(expandedFolders: result.foldersAboveMatches).map { row in
                String(repeating: "  ", count: row.depth) + row.entry.path.name
            }, "The rows of \(text)")
            if text == "le" { nodesShown = shownNodes(of: outlineView) }
            if text == "lecture" && !nodesShown.isEmpty {
                for (path, node) in shownNodes(of: outlineView) { XCTAssertIdentical(node, nodesShown[path], "\(path) keeps its node") }
                nodesShown = [:]
            }
        }
    }

    /// A letter that leaves the rows as they are still marks more of their names, and a folder the person closed stays
    /// closed and opens on what the new text matches.
    func testALetterThatKeepsTheRowsMarksMoreOfTheirNames() throws {
        let (controller, outlineView) = try showTreeAlone()
        let paths = try ["Course 1/Lecture 1.md", "Course 1/Lesson.md", "Course 2/Lecture 2.md"].map(VaultPath.init)
        let nameIndex = FileTreeNameIndex(entries: paths.map { path in VaultEntry(path: path, isDirectory: false, size: 1, modified: .distantPast) },
                                          sortOrder: .alphabetical)
        let closedFolder = try VaultPath("Course 1"), openFolder = try VaultPath("Course 2")
        func show(_ text: String, expanded: Set<VaultPath>) throws {
            controller.showFilter(FilteredFileTree.Filter(isFiltering: true, result: try XCTUnwrap(nameIndex.filter(text)), expandedFolders: expanded))
            outlineView.layoutSubtreeIfNeeded()
        }
        func markedLength(ofRow row: Int) throws -> Int {
            let title = try XCTUnwrap(outlineView.view(atColumn: 0, row: row, makeIfNecessary: true) as? FileTreeCellView).drawnTitle
            var length = 0
            title.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: title.length)) { color, range, _ in length += color == nil ? 0 : range.length }
            return length
        }
        try show("le", expanded: [closedFolder, openFolder])
        XCTAssertEqual(shownRows(of: outlineView), ["Course 1", "  Lecture 1.md", "  Lesson.md", "Course 2", "  Lecture 2.md"])
        try show("le", expanded: [openFolder])
        XCTAssertEqual(shownRows(of: outlineView), ["Course 1", "Course 2", "  Lecture 2.md"], "The person closed Course 1.")
        try show("lec", expanded: [openFolder])
        try show("lect", expanded: [openFolder])
        XCTAssertEqual(shownRows(of: outlineView), ["Course 1", "Course 2", "  Lecture 2.md"], "It stays closed at the next letters.")
        XCTAssertEqual(try markedLength(ofRow: 2), 4, "The four letters typed are marked.")
        try show("lect", expanded: [closedFolder, openFolder])
        XCTAssertEqual(shownRows(of: outlineView), ["Course 1", "  Lecture 1.md", "Course 2", "  Lecture 2.md"], "Lesson no longer matches.")
    }

    /// A tree in a window, without a sidebar around it.
    private func showTreeAlone() throws -> (controller: FileTreeController, outlineView: FileTreeOutlineView) {
        let controller = FileTreeController(workspace: device.makeWorkspace())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.makeScrollView()
        window.showInvisibly()
        windows.append(window)
        return (controller, try XCTUnwrap(controller.outlineView))
    }

    private func filter(_ text: String, folderCount: Int) throws -> FilteredFileTree.Filter {
        let entries = try (0..<folderCount).map { number in
            VaultEntry(path: try VaultPath(String(format: "Folder %04d/Lecture %04d.md", number, number)), isDirectory: false, size: 1, modified: .now)
        }
        let result = try XCTUnwrap(FileTreeNameIndex(entries: entries, sortOrder: .alphabetical).filter(text))
        return FilteredFileTree.Filter(isFiltering: true, result: result, expandedFolders: result.foldersAboveMatches)
    }

    /// Each folder a letter unfolds laid the rows on screen out again: a letter that found notes in 1,000 folders stopped the
    /// sidebar for half a second. They unfold as one change now, so the tree takes its new height once.
    func testTheFoldersALetterUnfoldsAreLaidOutTogether() throws {
        let (controller, outlineView) = try showTreeAlone()
        let resizes = ViewResizeCounter(of: outlineView)
        controller.showFilter(try filter("lecture", folderCount: 200))
        outlineView.layoutSubtreeIfNeeded()
        XCTAssertEqual(outlineView.numberOfRows, 400)
        XCTAssertEqual(shownRows(of: outlineView).prefix(3), ["Folder 0000", "  Lecture 0000.md", "Folder 0001"])
        XCTAssertLessThan(resizes.count, 10, "The rows were laid out for each folder.")
    }

    /// AppKit made the triangles of all rows on screen again for each letter typed in the filter, and kept the ones before.
    func testTheFoldersKeepTheirTrianglesFromOneLetterToTheNext() throws {
        let (controller, outlineView) = try showTreeAlone()
        let wide = try filter("lecture", folderCount: 200), narrow = try filter("lecture 000", folderCount: 200)
        var seenTriangles: [NSView] = []
        var mostOnScreen = 0
        for shownFilter in Array(repeating: [wide, narrow], count: 6).flatMap(\.self) {
            // As between two letters: the rows of the last one are let go.
            autoreleasepool {
                controller.showFilter(shownFilter)
                outlineView.layoutSubtreeIfNeeded()
            }
            var triangles: [NSView] = []
            outlineView.enumerateAvailableRowViews { rowView, row in
                let button = rowView.subviews.first { subview in subview.identifier == NSOutlineView.disclosureButtonIdentifier } as? NSButton
                let isFolder = (outlineView.item(atRow: row) as? FileTreeNode)?.entry.isDirectory == true
                XCTAssertEqual(button != nil, isFolder, "Row \(row)")
                if let button {
                    XCTAssertEqual(button.state, .on, "Row \(row) is an unfolded folder.")
                    triangles.append(button)
                }
            }
            mostOnScreen = max(mostOnScreen, triangles.count)
            for triangle in triangles where !seenTriangles.contains(where: { seenTriangle in seenTriangle === triangle }) { seenTriangles.append(triangle) }
        }
        XCTAssertGreaterThan(mostOnScreen, 5)
        XCTAssertLessThanOrEqual(seenTriangles.count, mostOnScreen * 2, "New triangles were made for each letter.")
    }

    /// The triangle held down while the rows are loaded again (iCloud brings files) went to another folder's row, still pressed.
    func testATriangleHeldDownDuringAReloadMovesToNoOtherFolder() throws {
        let (controller, outlineView) = try showTreeAlone()
        controller.showFilter(try filter("lecture", folderCount: 200))
        outlineView.layoutSubtreeIfNeeded()
        let triangle = try XCTUnwrap(outlineView.rowView(atRow: 0, makeIfNecessary: false)?.subviews.first { subview in
            subview.identifier == NSOutlineView.disclosureButtonIdentifier
        } as? NSButton)
        triangle.isHighlighted = true
        for text in ["lecture 000", "lecture"] {
            controller.showFilter(try filter(text, folderCount: 200))
            outlineView.layoutSubtreeIfNeeded()
            XCTAssertEqual(outlineView.row(for: triangle), -1, "The rows for \(text)")
        }
        triangle.isHighlighted = false
    }

    /// While a filter shows, a found file is often in a folder the tree has not listed, and Copy left it out (HUNT-475).
    func testCopyTakesARowTheFilterFoundInAFolderNeverOpened() async throws {
        let workspace = try await indexedWorkspace()
        let (_, outlineView) = try await showSidebar(of: workspace)
        workspace.fileTreeContents.filter.text = "Week 1"
        try await waitUntil { self.shownRows(of: outlineView) == ["Courses", "  Week 1.md"] }
        outlineView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("FileTreeCopy-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        try XCTUnwrap((outlineView as? FileTreeOutlineView)?.controller).copyChosenItems(to: pasteboard)
        let copiedFiles = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(copiedFiles?.map(\.lastPathComponent), ["Week 1.md"])
    }

    /// Dropped together, each item offered an Undo of its own, and only the last could be taken back (HUNT-474).
    func testSeveralRowsDroppedOnAFolderMoveTogetherWithOneUndo() async throws {
        let workspace = try await indexedWorkspace(files: ["Course/Plan.md", "Lecture.md", "Notes.md"])
        let (_, outlineView) = try await showSidebar(of: workspace)
        let root = try XCTUnwrap(workspace.folderAccess?.root)
        let items = ["Lecture.md", "Notes.md"].map { name in VaultItemTransfer(path: name, vaultRoot: root) }
        XCTAssertTrue(workspace.takeDroppedItems(items, into: try VaultPath("Course")))
        let movedFiles = ["Lecture.md", "Notes.md"].map { name in root.appendingPathComponent("Course/" + name) }
        let exists: (URL) -> Bool = { file in FileManager.default.fileExists(atPath: file.path) }
        try await waitUntil("both are in the folder") { movedFiles.allSatisfy(exists) }
        let history = try XCTUnwrap(outlineView.undoManager)
        try await waitUntil("Edit › Undo takes back the drop") { history.canUndo }
        history.undo()
        try await waitUntil("one Undo puts both back") { !movedFiles.contains(where: exists) }
        XCTAssertTrue(["Lecture.md", "Notes.md"].allSatisfy { name in exists(root.appendingPathComponent(name)) })
    }

    func testTheCommandPutsTheCursorInTheFilterField() async throws {
        let workspace = try await indexedWorkspace()
        let (shownWindow, _) = try await showSidebar(of: workspace)
        workspace.sidebarSearch.query = "steak"
        try await waitUntil { self.filterField(in: shownWindow) == nil }
        XCTAssertTrue(GraphiteCommand.filterFiles.isAvailable(on: .macOS) && GraphiteCommand.filterFiles.isAvailable(on: .iPadOS))
        let window = WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {},
                                   showSidebar: {}, showLinksInspector: {}, create: { _ in }, showTemplatePicker: {}, showTabOverview: {})
        let command = try XCTUnwrap(WorkspaceCommandList.commands(for: workspace, window: window).first { command in command.id == "filter-files" })
        command.run()
        XCTAssertEqual(workspace.sidebarSearch.query, "", "The Files panel comes back in place of the search")
        try await waitUntil { (shownWindow.firstResponder as? NSTextView)?.delegate === self.filterField(in: shownWindow) }
    }
}
#endif
