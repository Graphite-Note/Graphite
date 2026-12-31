/**
 * File: WorkspaceListingWorkTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: What a change in the vault costs the workspace, counted in listings done and versions moved.
 *
 * Authors: Bahey Shalash
 * Version: 0.13
 * Date: 30/12/2026
 */

import XCTest
import Observation
import PDFKit
import SwiftUI
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

/// What a change costs, in listings done and versions moved. The real vault has 24,712 files
/// at its root, where one listing is one metadata read each and about 360,000 comparisons.
@MainActor
final class WorkspaceListingWorkTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
        try await super.tearDown()
    }

    private func opened(files: [String: String], clock: (any ApplicationClock)? = nil) async throws -> (workspace: WorkspaceModel, vault: URL, store: VaultStore) {
        let vault = try testBed.makeVault(files: files)
        let device = try testBed.isolatedDevice()
        let workspace = clock.map { clock in device.makeWorkspace(clock: clock) } ?? device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        return (workspace, vault, try XCTUnwrap(workspace.store))
    }

    // MARK: HUNT-026

    func testTheRestoredNoteIsShownBeforeTheRootIsListed() async throws {
        let vault = try testBed.makeVault(files: ["Note.md": "text", "Other.md": "text"])
        let device = try testBed.isolatedDevice()
        let firstLaunch = device.makeWorkspace()
        try await firstLaunch.openFolderAsVault(vault)
        await firstLaunch.open(try VaultPath("Note.md"))
        firstLaunch.saveTabLayout()
        let vaultToReopen = try XCTUnwrap(firstLaunch.vaultLibrary.list.mostRecentlyOpened)
        firstLaunch.windowDidClose()

        let workspace = device.makeWorkspace()
        @MainActor final class FirstListing { var tabPathWhenItArrived: VaultPath?; var storeWasSet = false }
        let firstListing = FirstListing()
        // Stands by until the root's entries are about to be set for the first time with
        // anything in them; the switch to the vault sets them to nothing first.
        func watchForFirstListing() {
            withObservationTracking { _ = workspace.listings.hasListedRoot } onChange: {
                MainActor.assumeIsolated {
                    guard !workspace.listings.hasListedRoot else { return }
                    firstListing.tabPathWhenItArrived = workspace.layout.activeTab.path
                    firstListing.storeWasSet = workspace.store != nil
                }
            }
        }
        watchForFirstListing()
        await workspace.openVaultOfWindow(vaultToReopen.id, tabs: .vaultsLast, showing: nil)

        XCTAssertTrue(firstListing.storeWasSet)
        XCTAssertEqual(firstListing.tabPathWhenItArrived, try VaultPath("Note.md"), "The note's tab is back before the root's listing arrives.")
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Note.md", "Other.md"])
        XCTAssertEqual(try XCTUnwrap(workspace.store).directoryListingCount, 1, "The root is listed once when a vault opens.")
        XCTAssertTrue(workspace.listings.hasListedRoot)
    }

    func testAVaultThatCannotBeReadIsRefusedAndTheOpenOneStays() async throws {
        let (workspace, _, store) = try await opened(files: ["Note.md": "text"])
        let missingFolder = try TemporaryVault.make(prefix: "MissingParent", for: self).root.appendingPathComponent("Missing")
        do {
            try await workspace.openFolderAsVault(missingFolder)
            XCTFail("A folder that is not there does not open")
        } catch {}
        XCTAssertTrue(workspace.store === store)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Note.md"])
    }

    // MARK: Sorting by modified time

    /// The lists kept the order they had when the vault opened: a note written in stayed under older ones, as only another
    /// app's change placed a file again.
    func testANoteSavedInAVaultSortedByModifiedTimeGoesFirst() async throws {
        let (workspace, vault, store) = try await opened(files: ["Older.md": "text", "Newer.md": "text", "Folder/Inside.md": "text"])
        for (name, age) in [("Older.md", 2_000.0), ("Newer.md", 1_000), ("Folder/Inside.md", 3_000)] {
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: vault.appendingPathComponent(name).path)
        }
        await workspace.listings.listAgain()
        var settings = workspace.vaultSettings
        settings.fileSortOrder = .byModifiedTime
        await workspace.updateVaultSettings(settings)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Folder", "Newer.md", "Older.md"])
        let listingsBefore = store.directoryListingCount, versionsBefore = workspace.listings.folderVersions

        await workspace.open(try VaultPath("Older.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        session.text = "written in"
        try await session.save()

        let newestFirst = ["Folder", "Older.md", "Newer.md"]
        try await waitUntil { workspace.listings.rootEntries.map(\.path.rawValue) == newestFirst }
        try await waitUntil { workspace.listings.folderVersions[.root] != versionsBefore[.root] }
        XCTAssertEqual(store.directoryListingCount, listingsBefore, "Only the file saved is read.")

        // The next saves of the same note, one every few seconds of writing, move nothing.
        let versionsOnceListed = workspace.listings.folderVersions, indexVersionOnceListed = workspace.indexVersion
        session.text = "written in again"
        try await session.save()
        try await waitUntil { workspace.indexVersion > indexVersionOnceListed }
        XCTAssertEqual(workspace.listings.folderVersions, versionsOnceListed)

        // A note in a folder has that folder list itself again.
        let folder = try VaultPath("Folder")
        await workspace.open(try VaultPath("Folder/Inside.md"))
        let sessionInFolder = try XCTUnwrap(workspace.markdownSession)
        sessionInFolder.text = "written in"
        try await sessionInFolder.save()
        try await waitUntil { workspace.listings.folderVersions[folder] != versionsOnceListed[folder] }
    }

    /// Two notes of a folder written in turns had the folder, with thousands of files perhaps, read at each turn.
    func testNotesSavedInTurnsMoveInTheListingOfTheirFolderWithoutReadingItAgain() async throws {
        // The clock stands still: a report of the system about these files, after which every folder is read, never comes.
        let (workspace, vault, store) = try await opened(files: ["Folder/A.md": "text", "Folder/B.md": "text", "Folder/C.md": "text"], clock: ManualClock())
        for (name, age) in [("A.md", 3_000.0), ("B.md", 2_000), ("C.md", 1_000)] {
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: vault.appendingPathComponent("Folder/" + name).path)
        }
        var settings = workspace.vaultSettings
        settings.fileSortOrder = .byModifiedTime
        await workspace.updateVaultSettings(settings)
        let folder = try VaultPath("Folder")
        func listedNames() async throws -> [String] {
            try await workspace.listings.children(of: folder, in: store, sortedBy: .byModifiedTime).map(\.path.stem)
        }
        /// The file list asks for a folder once its version moved.
        func write(in name: String) async throws {
            let version = workspace.listings.folderVersions[folder]
            await workspace.open(try VaultPath("Folder/" + name))
            let session = try XCTUnwrap(workspace.markdownSession)
            session.text += " more"
            try await session.save()
            try await waitUntil { workspace.listings.folderVersions[folder] != version }
        }
        let namesBefore = try await listedNames()
        XCTAssertEqual(namesBefore, ["C", "B", "A"])
        try await write(in: "A.md")
        let namesOnceSaved = try await listedNames()
        XCTAssertEqual(namesOnceSaved, ["A", "C", "B"])

        let listingsBefore = store.directoryListingCount
        for (name, expectedNames) in [("B.md", ["B", "A", "C"]), ("A.md", ["A", "B", "C"]), ("B.md", ["B", "A", "C"])] {
            try await write(in: name)
            let names = try await listedNames()
            XCTAssertEqual(names, expectedNames)
        }
        XCTAssertEqual(store.directoryListingCount, listingsBefore, "Only the file saved is read.")

        // What another app does there is read from the folder.
        try "text".write(to: vault.appendingPathComponent("Folder/D.md"), atomically: true, encoding: .utf8)
        await workspace.applyExternalChanges(.items(files: [try VaultPath("Folder/D.md")], folders: []))
        let namesWithTheNewNote = try await listedNames()
        XCTAssertEqual(namesWithTheNewNote, ["D", "B", "A", "C"])
        XCTAssertGreaterThan(store.directoryListingCount, listingsBefore)
        // The folder asked for again without a save, as when it is unfolded, is read too.
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Folder/C.md"))
        let namesWithoutTheDeletedNote = try await listedNames()
        XCTAssertEqual(namesWithoutTheDeletedNote, ["D", "B", "A"])
    }

    /// A note made in the folder is the newest there: the note saved last kept its place under it, however often it was
    /// written in after that.
    func testTheNoteSavedLastGoesFirstAgainOnceAnotherWasMadeInItsFolder() async throws {
        // As above: only what the test does has a folder read.
        let (workspace, vault, store) = try await opened(files: ["Folder/A.md": "text", "Folder/B.md": "text"], clock: ManualClock())
        for (name, age) in [("A.md", 2_000.0), ("B.md", 1_000)] {
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: vault.appendingPathComponent("Folder/" + name).path)
        }
        var settings = workspace.vaultSettings
        settings.fileSortOrder = .byModifiedTime
        await workspace.updateVaultSettings(settings)
        let folder = try VaultPath("Folder"), newNote = try VaultPath("Folder/New.md")
        await workspace.open(try VaultPath("Folder/A.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        for expectedNames in [["A", "B"], ["A", "New", "B"]] {
            let version = workspace.listings.folderVersions[folder]
            session.text += " more"
            try await session.save()
            try await waitUntil { workspace.listings.folderVersions[folder] != version }
            let names = try await workspace.listings.children(of: folder, in: store, sortedBy: .byModifiedTime).map(\.path.stem)
            XCTAssertEqual(names, expectedNames)
            guard expectedNames.count == 2 else { continue }
            _ = try await store.save(Data("text".utf8), at: newNote, expecting: .absent)
            await workspace.showInListings(newNote)
        }
    }

    /// Another save has the list ask again and cancel what it asked before: the file of the first save was placed only in the
    /// listing nobody took.
    func testAListingAskedForWhileAnotherIsUnderWayHasTheFilesOfBoth() async throws {
        // As above: only what the test does has a folder read.
        let (workspace, vault, store) = try await opened(files: ["Folder/A.md": "text", "Folder/B.md": "text", "Folder/C.md": "text"], clock: ManualClock())
        let folder = try VaultPath("Folder"), noteB = try VaultPath("Folder/B.md"), noteC = try VaultPath("Folder/C.md")
        func setAge(_ age: TimeInterval, of name: String) throws {
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: vault.appendingPathComponent("Folder/" + name).path)
        }
        for (name, age) in [("A.md", 3_000.0), ("B.md", 5_000), ("C.md", 4_000)] { try setAge(age, of: name) }
        workspace.listings.listingsAfterSaves.recordSave(of: try VaultPath("Folder/A.md"))
        let namesBefore = try await workspace.listings.children(of: folder, in: store, sortedBy: .byModifiedTime).map(\.path.stem)
        XCTAssertEqual(namesBefore, ["A", "C", "B"])
        let listingsBefore = store.directoryListingCount

        try setAge(2_000, of: "B.md")
        try setAge(1_000, of: "C.md")
        workspace.listings.listingsAfterSaves.recordSave(of: noteB)
        // Both begin before either goes on: the main actor runs what was asked of it in turn.
        let firstListing = Task { try await workspace.listings.children(of: folder, in: store, sortedBy: .byModifiedTime) }
        let secondListing = Task {
            workspace.listings.listingsAfterSaves.recordSave(of: noteC)
            firstListing.cancel()
            return try await workspace.listings.children(of: folder, in: store, sortedBy: .byModifiedTime)
        }
        let names = try await secondListing.value.map(\.path.stem)
        XCTAssertEqual(names, ["C", "B", "A"])
        if case .success = await firstListing.result { XCTFail("The list takes the listing it cancelled over the newer one") }
        XCTAssertEqual(store.directoryListingCount, listingsBefore)
    }

    func testASaveInAVaultSortedByNameListsNothing() async throws {
        let (workspace, _, store) = try await opened(files: ["A.md": "text", "B.md": "text"])
        await workspace.open(try VaultPath("B.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let listingsBefore = store.directoryListingCount, versionsBefore = workspace.listings.folderVersions, indexVersionBefore = workspace.indexVersion
        session.text = "written in"
        try await session.save()
        try await waitUntil { workspace.indexVersion > indexVersionBefore }
        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertEqual(workspace.listings.folderVersions, versionsBefore)
    }

    // MARK: HUNT-933

    func testChangesOfAVaultLeftMeanwhileAreNotListedInTheNext() async throws {
        let (workspace, _, firstStore) = try await opened(files: ["First.md": "text"])
        let changesOfFirstVault = await firstStore.entries(at: [try VaultPath("First.md")])
        try await workspace.openFolderAsVault(try testBed.makeVault(files: ["Second.md": "text"]))
        try await waitUntil { workspace.listings.rootEntries.map(\.path.rawValue) == ["Second.md"] }

        await workspace.listings.placeInRoot(changesOfFirstVault, of: firstStore)

        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Second.md"])
    }

    // MARK: HUNT-027

    func testAChangeToAHiddenFileListsNothing() async throws {
        let (workspace, vault, store) = try await opened(files: ["Note.md": "text", ".obsidian/workspace.json": "{}", "Folder/Inside.md": "text"])
        workspace.expandedFolders.insert(try VaultPath("Folder"))
        let listingsBefore = store.directoryListingCount, directoryVersionBefore = workspace.listings.everyFolderVersion, drawingVersionBefore = workspace.drawingVersion
        let refresh = ExternalChangeRefresh(changedLocations: [vault.appendingPathComponent(".obsidian/workspace.json")], root: vault, maximumFileCount: 200)
        XCTAssertEqual(refresh, .nothingShown)

        await workspace.applyExternalChanges(refresh)

        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertEqual(workspace.listings.everyFolderVersion, directoryVersionBefore)
        XCTAssertEqual(workspace.drawingVersion, drawingVersionBefore)
        XCTAssertTrue(workspace.listings.folderVersions.isEmpty)
    }

    /// iCloud reports each file it uploads, downloads or sets an attribute of. The sidebars, open bases and search panels read
    /// the index again whenever its version moves.
    func testFilesASyncOnlyTouchedMoveNoIndexVersion() async throws {
        let (workspace, vault, _) = try await opened(files: ["Note.md": "text", "Folder/Inside.md": "text", ".obsidian/app.json": "{}"])
        let touched = try ["Note.md", "Folder/Inside.md"].map { name in try VaultPath(name) }
        for path in touched { XCTAssertEqual(setxattr(vault.appendingPathComponent(path.rawValue).path, "com.graphite.test", "x", 1, 0, 0), 0) }
        let versionBefore = workspace.indexVersion

        await workspace.refreshIndexAndRecordChange(for: touched)
        XCTAssertEqual(workspace.indexVersion, versionBefore, "The index holds these files as they are.")

        try "longer text".write(to: vault.appendingPathComponent("Note.md"), atomically: true, encoding: .utf8)
        await workspace.refreshIndexAndRecordChange(for: touched)
        XCTAssertEqual(workspace.indexVersion, versionBefore + 1, "A changed note among them is a change.")

        await workspace.refreshIndexAndRecordChange(for: [try VaultPath(".obsidian/app.json")])
        XCTAssertEqual(workspace.indexVersion, versionBefore + 2, "The index holds no hidden file, so it cannot tell.")
    }

    func testStyleChangesAreFoundAmongManyReportedNotes() {
        let vault = URL(fileURLWithPath: "/Vault", isDirectory: true)
        let notes = Set((0..<500).map { index in vault.appendingPathComponent("Folder/Note \(index).md") })
        let onlyNotes = ExternalStyleChanges(changedLocations: notes)
        XCTAssertFalse(onlyNotes.changesSettings)
        XCTAssertFalse(onlyNotes.changesThemesOrSnippets)

        let withSnippet = ExternalStyleChanges(changedLocations: notes.union([vault.appendingPathComponent(".obsidian/snippets/boxes.css")]))
        XCTAssertFalse(withSnippet.changesSettings)
        XCTAssertTrue(withSnippet.changesThemesOrSnippets)

        let withAppearance = ExternalStyleChanges(changedLocations: notes.union([vault.appendingPathComponent(".obsidian/appearance.json")]))
        XCTAssertTrue(withAppearance.changesSettings)
        XCTAssertFalse(withAppearance.changesThemesOrSnippets)

        XCTAssertFalse(withSnippet.changesFolderLooks)
        for name in ["graphite-folder-styles.json", "graphite-folder-icons/0123456789abcdef.png"] {
            XCTAssertTrue(ExternalStyleChanges(changedLocations: notes.union([vault.appendingPathComponent(".obsidian/" + name)])).changesFolderLooks)
        }
    }

    func testAChangedFileInTheRootIsPlacedInItsListingWithoutListing() async throws {
        let (workspace, vault, store) = try await opened(files: ["B.md": "text", "D.md": "text", "Folder/Inside.md": "text"])
        let listingsBefore = store.directoryListingCount, directoryVersionBefore = workspace.listings.everyFolderVersion
        try Data("new".utf8).write(to: vault.appendingPathComponent("C.md"))
        try FileManager.default.removeItem(at: vault.appendingPathComponent("D.md"))
        try Data("longer text".utf8).write(to: vault.appendingPathComponent("B.md"))
        let changes = ["C.md", "D.md", "B.md"].map { name in vault.appendingPathComponent(name) }

        await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: Set(changes), root: vault, maximumFileCount: 200))

        XCTAssertEqual(store.directoryListingCount, listingsBefore, "No file of the root's 24,712 is read but those that changed.")
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Folder", "B.md", "C.md"])
        XCTAssertEqual(workspace.listings.rootEntries.first { entry in entry.path.name == "B.md" }?.size, 11)
        XCTAssertEqual(workspace.listings.everyFolderVersion, directoryVersionBefore, "Expanded folders are not told to list themselves.")
        XCTAssertEqual(workspace.listings.folderVersions, [.root: 1])
    }

    /// Both names lead to the item on this Mac's volume; the file presenter reports each as changed.
    func testAnItemAnotherAppRenamedByItsCapitalsAloneIsListedAndIndexedOnce() async throws {
        let (workspace, vault, _) = try await opened(files: ["note.md": "text", "course/Inside.md": "text"])
        let index = try XCTUnwrap(workspace.index)
        for (oldName, newName) in [("note.md", "Note.md"), ("course", "Course")] {
            XCTAssertEqual(rename(vault.appendingPathComponent(oldName).path, vault.appendingPathComponent(newName).path), 0)
        }
        let reported = ["note.md", "Note.md", "course", "Course"].map { name in vault.appendingPathComponent(name) }

        await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: Set(reported), root: vault, maximumFileCount: 200))

        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Course", "Note.md"])
        let expectedPaths = ["Course/Inside.md", "Note.md"]
        try await waitUntil { (try? await index.paths(inside: .root).map(\.rawValue).sorted()) == expectedPaths }
    }

    /// The tab kept the old capitals: its saves reached the file, but no search found the text, as the index knows the new name.
    func testAnOpenTabGoesOnUnderTheCapitalsAnotherAppGaveItsFile() async throws {
        let (workspace, vault, _) = try await opened(files: ["note.md": "text", "course/Inside.md": "text"])
        let index = try XCTUnwrap(workspace.index)
        await workspace.open(try VaultPath("course/Inside.md"))
        await workspace.open(try VaultPath("note.md"), placement: .newTab)
        let session = try XCTUnwrap(workspace.markdownSession)
        for (oldName, newName) in [("note.md", "Note.md"), ("course", "Course")] {
            XCTAssertEqual(rename(vault.appendingPathComponent(oldName).path, vault.appendingPathComponent(newName).path), 0)
        }
        let reported = ["note.md", "Note.md", "course", "Course"].map { name in vault.appendingPathComponent(name) }

        await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: Set(reported), root: vault, maximumFileCount: 200))

        XCTAssertEqual(workspace.layout.allTabs.compactMap(\.path?.rawValue).sorted(), ["Course/Inside.md", "Note.md"])
        XCTAssertTrue(workspace.markdownSession === session, "The note goes on in its own session, with its undo history.")
        XCTAssertEqual(session.path.rawValue, "Note.md")
        session.text = "zeppelin"
        try await session.save()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasSuffix(".md") }, ["Note.md"])
        try await waitUntil { (try? await index.search("zeppelin").results.map(\.path.rawValue)) == ["Note.md"] }
    }

    /// Many names changed at once are not reported by name, and none of them while Graphite is away.
    func testAnOpenTabGoesOnUnderNewCapitalsThatWereNotReportedByName() async throws {
        for comesToFront in [false, true] {
            let (workspace, vault, _) = try await opened(files: ["note.md": "text", "course/week.md": "text"])
            await workspace.open(try VaultPath("course/week.md"))
            await workspace.open(try VaultPath("note.md"), placement: .newTab)
            let session = try XCTUnwrap(workspace.markdownSession)
            for (oldName, newName) in [("note.md", "Note.md"), ("course/week.md", "course/Week.md"), ("course", "Course")] {
                XCTAssertEqual(rename(vault.appendingPathComponent(oldName).path, vault.appendingPathComponent(newName).path), 0)
            }

            if comesToFront { await workspace.refreshAfterComingToFront() } else { await workspace.applyExternalChanges(.wholeVault) }

            XCTAssertEqual(workspace.layout.allTabs.compactMap(\.path?.rawValue).sorted(), ["Course/Week.md", "Note.md"], "To front: \(comesToFront)")
            XCTAssertTrue(workspace.markdownSession === session)
            XCTAssertEqual(session.path.rawValue, "Note.md")
        }
    }

    func testAChangeInAFolderNamesThatFolderAndNoOther() async throws {
        let (workspace, vault, store) = try await opened(files: ["Top.md": "text", "Folder/Inside.md": "text", "Other/Elsewhere.md": "text"])
        let listingsBefore = store.directoryListingCount, directoryVersionBefore = workspace.listings.everyFolderVersion
        let entriesBefore = workspace.listings.rootEntries
        try Data("changed".utf8).write(to: vault.appendingPathComponent("Folder/Inside.md"))

        await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [vault.appendingPathComponent("Folder/Inside.md")], root: vault, maximumFileCount: 200))

        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertEqual(workspace.listings.folderVersions, [try VaultPath("Folder"): 1])
        XCTAssertEqual(workspace.listings.everyFolderVersion, directoryVersionBefore)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path), entriesBefore.map(\.path))
    }

    func testAFolderReportedIsListedAndScannedOnItsOwn() async throws {
        let (workspace, vault, store) = try await opened(files: ["Top.md": "text", "Synced/Old.md": "text", "Other/Elsewhere.md": "text"])
        let index = try XCTUnwrap(workspace.index)
        let listingsBefore = store.directoryListingCount
        try Data("new needle".utf8).write(to: vault.appendingPathComponent("Synced/New.md"))
        // Outside the folder, so the folder's scan does not see it.
        try Data("unrelated needle".utf8).write(to: vault.appendingPathComponent("Other/Unreported.md"))

        await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [vault.appendingPathComponent("Synced")], root: vault, maximumFileCount: 200))

        try await waitUntil {
            let found = (try? await index.search("needle").results.map(\.path.rawValue)) ?? []
            return found == ["Synced/New.md"]
        }
        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertEqual(workspace.listings.folderVersions[try VaultPath("Synced")], 1)
        XCTAssertEqual(workspace.listings.folderVersions[.root], 1, "Its entry in the folder above may be new.")
    }

    /// A sync, or a copy that changes no file, reports folders again and again. Each report rebuilt every open document and
    /// drew all its pictures again.
    func testAFolderReportedRebuildsOpenDocumentsOnlyOnceItsScanFindsAChange() async throws {
        let (workspace, vault, _) = try await opened(files: ["Open.md": "![[Picture.png]]", "Synced/Old.md": "text"])
        await workspace.open(try VaultPath("Open.md"))
        func reportTheFolder() async throws {
            await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [vault.appendingPathComponent("Synced")], root: vault, maximumFileCount: 200))
            try await waitUntil { !workspace.indexScan.isRunning }
        }
        // What the vault's first scan found came before any report.
        try await reportTheFolder()
        let versionBefore = workspace.drawingVersion

        for _ in 0..<3 { try await reportTheFolder() }
        XCTAssertEqual(workspace.drawingVersion, versionBefore, "Was three rebuilds of the open documents.")

        try Data("not really a picture".utf8).write(to: vault.appendingPathComponent("Synced/Picture.png"))
        try await reportTheFolder()
        try await waitUntil { workspace.drawingVersion == versionBefore + 1 }
    }

    private func reportOnlyTheVaultFolder(_ workspace: WorkspaceModel, vault: URL) async {
        await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [vault], root: vault, maximumFileCount: 200))
    }

    func testTheVaultFolderReportedAloneListsAndRedrawsNothingWhileNothingChanged() async throws {
        let (workspace, vault, store) = try await opened(files: ["Top.md": "text", "Folder/Inside.md": "text"])
        let listingsBefore = store.directoryListingCount, drawingVersionBefore = workspace.drawingVersion

        for _ in 0..<3 { await reportOnlyTheVaultFolder(workspace, vault: vault) }
        // Follows the scans those reports asked for.
        workspace.startIndexing()
        try await waitUntil { !workspace.indexScan.isRunning }

        XCTAssertEqual(store.directoryListingCount, listingsBefore, "Was three listings: with 30,000 files at the root, 90,000 metadata reads.")
        XCTAssertEqual(workspace.drawingVersion, drawingVersionBefore, "Was three rebuilds of the open documents.")
    }

    func testAFileEditedAtTheRootWithOnlyTheVaultFolderReportedShowsWhenTheScanFindsIt() async throws {
        let (workspace, vault, store) = try await opened(files: ["Top.md": "text"])
        let listingsBefore = store.directoryListingCount, drawingVersionBefore = workspace.drawingVersion
        // Written in place: the root's date does not move.
        try Data("longer text".utf8).write(to: vault.appendingPathComponent("Top.md"))

        await reportOnlyTheVaultFolder(workspace, vault: vault)

        try await waitUntil { workspace.listings.rootEntries.first?.size == 11 }
        XCTAssertEqual(store.directoryListingCount, listingsBefore + 1)
        try await waitUntil { workspace.drawingVersion == drawingVersionBefore + 1 }
    }

    func testANameAddedAtTheRootWithOnlyTheVaultFolderReportedShowsAtOnce() async throws {
        let (workspace, vault, store) = try await opened(files: ["Top.md": "text"])
        let listingsBefore = store.directoryListingCount
        try Data("new".utf8).write(to: vault.appendingPathComponent("New.md"))
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: vault.path)

        await reportOnlyTheVaultFolder(workspace, vault: vault)

        XCTAssertEqual(store.directoryListingCount, listingsBefore + 1)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["New.md", "Top.md"])
    }

    // MARK: HUNT-028

    func testANewNoteOpensAndIsShownWithoutListing() async throws {
        let (workspace, _, store) = try await opened(files: ["Top.md": "text"])
        let listingsBefore = store.directoryListingCount

        await workspace.createNote(named: "New")

        XCTAssertEqual(workspace.selection, try VaultPath("New.md"))
        XCTAssertEqual(store.directoryListingCount, listingsBefore, "The root is not listed to show one new file.")
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["New.md", "Top.md"])
    }

    func testANewNoteInANewFolderShowsTheFolderAtTheRoot() async throws {
        let (workspace, _, store) = try await opened(files: ["Top.md": "text"])
        let listingsBefore = store.directoryListingCount

        await workspace.createNote(named: "Inside", in: try VaultPath("Made/Deep"))

        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["Made", "Top.md"])
        XCTAssertEqual(workspace.listings.folderVersions[try VaultPath("Made/Deep")], 1)
        XCTAssertEqual(workspace.listings.folderVersions[try VaultPath("Made")], 1)
    }

    // MARK: HUNT-039

    func testAScanThatFindsNothingChangedRedrawsNothing() async throws {
        let (workspace, _, _) = try await opened(files: ["Top.md": "text"])
        let versionBefore = workspace.indexVersion

        workspace.startIndexing()
        try await waitUntil { !workspace.indexScan.isRunning }

        XCTAssertEqual(workspace.indexVersion, versionBefore)
    }

    func testAScanThatFindsAChangeRedrawsWhatDependsOnTheIndex() async throws {
        let (workspace, vault, _) = try await opened(files: ["Top.md": "text"])
        let versionBefore = workspace.indexVersion
        try Data("new".utf8).write(to: vault.appendingPathComponent("New.md"))

        workspace.startIndexing()
        try await waitUntil { !workspace.indexScan.isRunning && workspace.indexVersion > versionBefore }
    }

    // MARK: HUNT-040

    func testANoteNotShownSyncingLeavesOpenDocumentsAlone() async throws {
        let (workspace, vault, _) = try await opened(files: ["Open.md": "plain text", "Elsewhere.md": "text"])
        await workspace.open(try VaultPath("Open.md"))
        let versionBefore = workspace.drawingVersion
        try Data("changed".utf8).write(to: vault.appendingPathComponent("Elsewhere.md"))

        await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [vault.appendingPathComponent("Elsewhere.md")], root: vault, maximumFileCount: 200))

        XCTAssertEqual(workspace.drawingVersion, versionBefore)
    }

    func testANotePictureOrPDFThatCanShowRebuildsOpenDocuments() async throws {
        let files = ["Open.md": "![[Embedded]]", "Embedded.md": "text", "Picture.png": "not really a picture", "Top.md": "![[Middle]]", "Middle.md": "![[Bottom]]", "Bottom.md": "text"]
        let (workspace, vault, _) = try await opened(files: files)
        await workspace.open(try VaultPath("Open.md"))
        var version = workspace.drawingVersion
        func report(_ name: String) async {
            await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: [vault.appendingPathComponent(name)], root: vault, maximumFileCount: 200))
        }

        await report("Embedded.md")
        XCTAssertEqual(workspace.drawingVersion, version + 1, "An embedded note shows in the open note.")
        version = workspace.drawingVersion

        // A picture is drawn again by its own embeds alone (HUNT-426): the open note is not rebuilt for it.
        let picture = try VaultPath("Picture.png")
        await report("Picture.png")
        XCTAssertEqual(workspace.drawingVersion, version, "Each embed of the picture is drawn again by its own file's change.")
        XCTAssertEqual(workspace.embeddedFileChanges.changeCount(of: picture), 1)
        XCTAssertEqual(workspace.embeddedFileChanges.changeCount(ofEmbedTarget: "Picture.png#page=1"), 1, "Found by the name an embed gives.")
        XCTAssertEqual(workspace.embeddedFileChanges.changeCount(ofEmbedTarget: "Other.png"), 0)

        await report("Bottom.md")
        XCTAssertEqual(workspace.drawingVersion, version, "Not embedded by the open note.")

        await workspace.open(try VaultPath("Top.md"))
        await report("Bottom.md")
        XCTAssertEqual(workspace.drawingVersion, version + 1, "Embedded through another note, which the index knows.")
    }

    /// HUNT-426: a picture or PDF changing elsewhere in the vault draws nothing of the open notes again; one an open note
    /// shows through a note it embeds rebuilds that note, which its embeds' names do not tell.
    func testAPictureIsDrawnAgainByItsOwnEmbedsAndThroughAnEmbeddedNoteRebuildsTheNote() async throws {
        let files = ["Open.md": "![[Shown.png]] and ![[Middle]]", "Middle.md": "![[Inside.png]]", "Shown.png": "picture", "Inside.png": "picture",
                     "Elsewhere.png": "picture", "Lecture.pdf": "not really a PDF"]
        let (workspace, vault, _) = try await opened(files: files)
        await workspace.open(try VaultPath("Open.md"))
        let version = workspace.drawingVersion
        func report(_ names: [String]) async {
            await workspace.applyExternalChanges(ExternalChangeRefresh(changedLocations: Set(names.map { name in vault.appendingPathComponent(name) }),
                                                                       root: vault, maximumFileCount: 200))
        }

        await report(["Elsewhere.png", "Lecture.pdf"])
        XCTAssertEqual(workspace.drawingVersion, version, "Shown by no open note: nothing is rebuilt.")
        await report(["Shown.png"])
        XCTAssertEqual(workspace.drawingVersion, version, "Embedded by the open note: its embed alone is drawn again.")
        XCTAssertEqual(workspace.embeddedFileChanges.changeCount(ofEmbedTarget: "Shown.png"), 1)
        XCTAssertEqual(workspace.embeddedFileChanges.changeCount(ofEmbedTarget: "Lecture.pdf"), 1)

        await report(["Inside.png"])
        XCTAssertEqual(workspace.drawingVersion, version + 1, "Shown through the embedded note, which the open note's embeds do not name.")
    }

    /// Graphite's own saves are not reported as another app's are: beside a note typed in, a note that embeds it went on
    /// showing it as it was.
    func testANoteSavedHereIsDrawnAgainWhereItIsEmbedded() async throws {
        let (workspace, _, _) = try await opened(files: ["Open.md": "![[Embedded#Part]]", "Embedded.md": "# Part\nbefore", "Alone.md": "before"])
        func type(_ text: String, in name: String) async throws {
            await workspace.open(try VaultPath(name))
            let session = try XCTUnwrap(workspace.markdownSession)
            session.text += text
            let indexVersion = workspace.indexVersion
            try await session.save()
            try await waitUntil { workspace.indexVersion > indexVersion }
        }

        try await type(" and after", in: "Alone.md")
        try await type(" and after", in: "Embedded.md")
        try await waitUntil { workspace.embeddedFileChanges.changeCount(ofEmbedTarget: "Embedded#Part") == 1 }
        XCTAssertEqual(workspace.embeddedFileChanges.changeCount(ofEmbedTarget: "Alone"), 0, "Embedded nowhere: nothing is drawn again.")
        XCTAssertEqual(workspace.drawingVersion, 0, "No document is rebuilt whole with every keystroke saved.")
    }

    #if os(macOS)
    /// A canvas card that embeds a note builds again once the note changed, and only then.
    func testACanvasCardFollowsTheNoteItEmbeds() async throws {
        let (workspace, vault, store) = try await opened(files: ["Embedded.md": "before"])
        let canvasPath = try VaultPath("Board.canvas"), index = try XCTUnwrap(workspace.index), source = "![[Embedded]]"
        let cache = CanvasCardRenderCache()
        func card(_ configuration: ReadingConfiguration) -> CanvasMarkdownContent {
            let environment = CanvasCardEnvironment(canvasPath: canvasPath, root: vault, index: index, configuration: configuration, renderCache: cache,
                                                    follow: { _, _, _ in }, open: { _ in }, openPDF: { _, _ in }, baseContext: nil, imageActions: nil)
            return CanvasMarkdownContent(source: source, sourcePath: canvasPath, environment: environment)
        }
        func shownText(_ configuration: ReadingConfiguration) -> String? {
            cache.build(of: source, sourcePath: canvasPath, root: vault, configuration: configuration).map { build in String(describing: build.blocks) }
        }
        var configuration = ReadingConfiguration(indexVersion: workspace.indexVersion)
        let window = NSWindow(contentRect: CGRect(x: -30_000, y: -30_000, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hostingView = NSHostingView(rootView: card(configuration))
        window.contentView = hostingView
        window.showInvisibly()
        defer { window.close() }
        try await waitUntil { shownText(configuration)?.contains("before") == true }

        let path = try VaultPath("Embedded.md"), revision = try await store.read(path).revision
        _ = try await store.save(Data("after".utf8), at: path, expecting: .revision(revision))
        let changes = EmbeddedFileChanges()
        changes.recordChanges(of: [try VaultPath("Elsewhere.md")])
        configuration.embeddedFileChangeCounts = changes.counts
        XCTAssertNotNil(shownText(configuration), "Another note's change builds nothing again.")
        changes.recordChanges(of: [path])
        configuration.embeddedFileChangeCounts = changes.counts
        XCTAssertNil(shownText(configuration))
        XCTAssertNotNil(cache.lastBuild(of: source, sourcePath: canvasPath), "The card is not empty meanwhile.")
        hostingView.rootView = card(configuration)
        try await waitUntil { shownText(configuration)?.contains("after") == true }
    }
    #endif

    /// The reading view builds a note again for a change of a file it embeds, and not for any other file's.
    func testTheReadingViewsVersionFollowsOnlyTheFilesTheNoteEmbeds() throws {
        let changes = EmbeddedFileChanges()
        let targets = ["Folder/Shown%20Picture.png", "Lecture.pdf#page=3", "Note"]
        var configuration = ReadingConfiguration(drawingVersion: 4, embeddedFileChangeCounts: changes.counts)
        let versionBefore = configuration.fileVersion(ofEmbedTargets: targets)
        XCTAssertEqual(versionBefore, 4)

        changes.recordChanges(of: [try VaultPath("Elsewhere.png"), try VaultPath("Other/Note2.md")])
        configuration.embeddedFileChangeCounts = changes.counts
        XCTAssertEqual(configuration.fileVersion(ofEmbedTargets: targets), versionBefore, "A file the note does not embed.")

        changes.recordChanges(of: [try VaultPath("Pictures/Shown Picture.png")])
        configuration.embeddedFileChangeCounts = changes.counts
        XCTAssertEqual(configuration.fileVersion(ofEmbedTargets: targets), versionBefore + 1, "A Markdown embed's path, its spaces written as %20.")
        XCTAssertEqual(configuration.fileVersion(of: try VaultPath("Pictures/Shown Picture.png")), 5)

        changes.recordChanges(of: [try VaultPath("Lecture.pdf")])
        configuration.embeddedFileChangeCounts = changes.counts
        XCTAssertEqual(configuration.fileVersion(ofEmbedTargets: targets), versionBefore + 2, "An embed of a PDF's page.")
    }

    // MARK: HUNT-041

    func testComingBackListsNothingWhenNothingMoved() async throws {
        let clock = ManualClock()
        let (workspace, vault, store) = try await opened(files: ["Top.md": "text", ".obsidian/app.json": "{}"], clock: clock)
        let listingsBefore = store.directoryListingCount, directoryVersionBefore = workspace.listings.everyFolderVersion

        workspace.noteLeftFront()
        clock.advance(by: .seconds(30))
        await workspace.refreshAfterComingToFront()

        XCTAssertEqual(store.directoryListingCount, listingsBefore)
        XCTAssertEqual(workspace.listings.everyFolderVersion, directoryVersionBefore)

        // A name added at the root moves the folder's date.
        try Data("new".utf8).write(to: vault.appendingPathComponent("New.md"))
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: vault.path)
        workspace.noteLeftFront()
        clock.advance(by: .seconds(30))
        await workspace.refreshAfterComingToFront()
        XCTAssertEqual(store.directoryListingCount, listingsBefore + 1)
        XCTAssertEqual(workspace.listings.rootEntries.map(\.path.rawValue), ["New.md", "Top.md"])
    }

    func testBeingAwayLongListsAgainWhateverTheFoldersDateSays() async throws {
        let clock = ManualClock()
        let (workspace, _, store) = try await opened(files: ["Top.md": "text"], clock: clock)
        let listingsBefore = store.directoryListingCount

        workspace.noteLeftFront()
        clock.advance(by: WorkspaceModel.awayTimeBeforeListingAgain)
        await workspace.refreshAfterComingToFront()

        XCTAssertEqual(store.directoryListingCount, listingsBefore + 1)
    }

    func testComingBackReadsSettingsAgainOnlyWhenAFileMoved() async throws {
        let (workspace, vault, _) = try await opened(files: ["Top.md": "text", ".obsidian/app.json": "{}"])
        XCTAssertEqual(workspace.vaultSettings.fileSortOrder, .alphabetical)
        let revisionBefore = workspace.settingsFilesRevisionAtLastReading
        await workspace.refreshAfterComingToFront()
        XCTAssertEqual(workspace.settingsFilesRevisionAtLastReading, revisionBefore)

        try Data("{\"fileSortOrder\":\"byModifiedTime\"}".utf8).write(to: vault.appendingPathComponent(".obsidian/app.json"))
        await workspace.refreshAfterComingToFront()
        XCTAssertEqual(workspace.vaultSettings.fileSortOrder, .byModifiedTime)
    }

    // MARK: HUNT-043

    func testAnIndexFinishedOnAnEarlierLaunchCountsWhileTheNextScanRuns() async throws {
        let vault = try testBed.makeVault(files: ["Top.md": "text"])
        let device = try testBed.isolatedDevice()
        let firstLaunch = device.makeWorkspace()
        try await firstLaunch.openFolderAsVault(vault)
        XCTAssertFalse(firstLaunch.indexScan.hasFinishedOnAnEarlierLaunch, "A first build says it is one.")
        try await waitUntil { firstLaunch.indexScan.hasFinished && !firstLaunch.indexScan.isRunning }
        firstLaunch.windowDidClose()
        let vaultToReopen = try XCTUnwrap(firstLaunch.vaultLibrary.list.mostRecentlyOpened)
        // The registry closes the index when its last lease ends.
        let secondLaunch = device.makeWorkspace()
        await secondLaunch.openVaultOfWindow(vaultToReopen.id, tabs: .vaultsLast, showing: nil)
        XCTAssertTrue(secondLaunch.indexScan.hasFinishedOnAnEarlierLaunch)
        XCTAssertTrue(secondLaunch.indexScan.isIndexUsable)
    }

    // MARK: HUNT-038

    func testAFolderListedAgainAsksAboutOnlyItsNewFiles() async throws {
        let (workspace, _, _) = try await opened(files: ["Top.md": "text"])
        try await waitUntil { workspace.conflictVersions.checkTask == nil && workspace.conflictVersions.pendingChecks.isEmpty }
        let conflictStore = try FakeConflictVersionStore()
        workspace.conflictVersions.store = conflictStore
        let listed = try ["A.md", "B.md"].map { name in try VaultPath("Folder/" + name) }

        workspace.conflictVersions.check(listedFiles: listed)
        try await waitUntil { workspace.conflictVersions.checkTask == nil && workspace.conflictVersions.pendingChecks.isEmpty }
        XCTAssertEqual(conflictStore.pathsAskedAbout.count, 2)

        workspace.conflictVersions.check(listedFiles: listed + [try VaultPath("Folder/C.md")])
        try await waitUntil { workspace.conflictVersions.checkTask == nil && workspace.conflictVersions.pendingChecks.isEmpty }
        XCTAssertEqual(conflictStore.pathsAskedAbout.count, 3)

        // A version gained or lost is reported as a change to the file, which asks again.
        workspace.conflictVersions.check([listed[0]])
        try await waitUntil { workspace.conflictVersions.checkTask == nil && workspace.conflictVersions.pendingChecks.isEmpty }
        XCTAssertEqual(conflictStore.pathsAskedAbout.count, 4)
    }

    func testAListingBeyondTheLimitKeepsItsFirstFilesAndARowOnScreenIsAskedAboutFirst() async throws {
        let (workspace, _, _) = try await opened(files: ["Top.md": "text"])
        try await waitUntil { workspace.conflictVersions.checkTask == nil && workspace.conflictVersions.pendingChecks.isEmpty }
        workspace.conflictVersions.checkTask = Task {} // Holds the queue still for this test.
        let manyPaths = try (0..<(ConflictVersionTracker.maximumPendingChecks + 100)).map { number in try VaultPath("Note \(number).md") }

        workspace.conflictVersions.check(listedFiles: manyPaths)

        XCTAssertEqual(workspace.conflictVersions.pendingChecks.count, ConflictVersionTracker.maximumPendingChecks)
        XCTAssertEqual(workspace.conflictVersions.pendingChecks.first, manyPaths[0], "The first rows of a list are kept; the last 5,000 used to be.")
        let lastPath = try XCTUnwrap(manyPaths.last)
        XCTAssertFalse(workspace.conflictVersions.pendingChecks.contains(lastPath))

        workspace.conflictVersions.checkRowShown(lastPath)
        XCTAssertEqual(workspace.conflictVersions.pendingChecks.first, lastPath)
        workspace.conflictVersions.forgetVault()
    }
}

/// HUNT-030: the file list's rows are kept up to date row by row.
@MainActor
final class FlattenedFileTreeTests: XCTestCase {
    private func entry(_ path: String, isDirectory: Bool = false) throws -> VaultEntry {
        VaultEntry(path: try VaultPath(path), isDirectory: isDirectory, size: 0, modified: .distantPast)
    }

    private func root(fileCount: Int) throws -> [VaultEntry] {
        try [entry("Folder", isDirectory: true), entry("Empty", isDirectory: true)] + (0..<fileCount).map { number in try entry("Note \(number).md") }
    }

    func testOpeningAndClosingAFolderBuildsOnlyItsOwnRows() throws {
        var tree = FlattenedFileTree()
        tree.setRootEntries(try root(fileCount: 24_712))
        let builtForTheRoot = tree.rowsBuiltCount
        XCTAssertEqual(builtForTheRoot, 24_714)
        let folder = try VaultPath("Folder")

        tree.setExpandedFolders([folder])
        XCTAssertEqual(tree.rowsBuiltCount, builtForTheRoot, "A folder not listed yet changes no row.")
        tree.setChildren(try [entry("Folder/A.md"), entry("Folder/B.md")], of: folder)
        XCTAssertEqual(tree.rowsBuiltCount, builtForTheRoot + 2, "Tapping a folder used to rebuild all 24,714 rows, twice.")
        XCTAssertEqual(tree.rows.prefix(4).map(\.id), ["Folder", "Folder/A.md", "Folder/B.md", "Empty"])
        XCTAssertEqual(tree.rows[1].depth, 1)

        tree.setChildren(try [entry("Folder/A.md"), entry("Folder/B.md")], of: folder)
        XCTAssertEqual(tree.rowsBuiltCount, builtForTheRoot + 2, "An unchanged listing touches nothing.")

        tree.setExpandedFolders([])
        XCTAssertEqual(tree.rowsBuiltCount, builtForTheRoot + 2)
        XCTAssertEqual(tree.rows.count, 24_714)
        XCTAssertEqual(tree.rows.prefix(2).map(\.id), ["Folder", "Empty"])

        tree.setExpandedFolders([folder])
        XCTAssertEqual(tree.rows.prefix(3).map(\.id), ["Folder", "Folder/A.md", "Folder/B.md"], "A folder opened again draws at once.")
    }

    /// The vault as generated names: 300 folders and 29,700 files at the root, with one folder
    /// of 500 files opened and closed.
    func testATapInAVaultOf30000FilesBuildsTheRowsOfTheFolderTapped() throws {
        var entries = try (0..<300).map { number in try entry("Folder \(number)", isDirectory: true) }
        for number in 0..<29_700 { entries.append(try entry("Note \(number).md")) }
        let folder = try VaultPath("Folder 7")
        let children = try (0..<500).map { number in try entry("Folder 7/Inside \(number).md") }
        var tree = FlattenedFileTree()
        tree.setRootEntries(entries)
        // What each tap and each listing arriving cost when the rows were built in the body.
        let wholeTreeRows = tree.rowsBuiltCount
        XCTAssertEqual(wholeTreeRows, 30_000)

        tree.setExpandedFolders([folder])
        XCTAssertEqual(tree.rowsBuiltCount - wholeTreeRows, 0, "Tapping a folder not listed yet: was 30,000.")
        tree.setChildren(children, of: folder)
        XCTAssertEqual(tree.rowsBuiltCount - wholeTreeRows, 500, "Its listing arriving: was 30,500.")
        tree.setChildren(children, of: folder)
        XCTAssertEqual(tree.rowsBuiltCount - wholeTreeRows, 500, "Listed again, the same: was 30,500.")
        tree.setExpandedFolders([])
        XCTAssertEqual(tree.rowsBuiltCount - wholeTreeRows, 500, "Folded: was 30,000.")
        XCTAssertEqual(tree.rows.count, 30_000)
        tree.setExpandedFolders([folder])
        XCTAssertEqual(tree.rowsBuiltCount - wholeTreeRows, 1_000, "Opened again: its own rows, was 30,500.")
        XCTAssertEqual(tree.rows.count, 30_500)
        XCTAssertEqual(tree.rows[8].id, "Folder 7/Inside 0.md")
    }

    func testFoldersInsideFoldersKeepTheirPlaces() throws {
        var tree = FlattenedFileTree()
        let outer = try VaultPath("Outer"), inner = try VaultPath("Outer/Inner")
        tree.setRootEntries(try [entry("Outer", isDirectory: true), entry("Top.md")])
        tree.setChildren(try [entry("Outer/Inner", isDirectory: true), entry("Outer/File.md")], of: outer)
        tree.setChildren(try [entry("Outer/Inner/Deep.md")], of: inner)

        tree.setExpandedFolders([outer, inner])
        XCTAssertEqual(tree.rows.map(\.id), ["Outer", "Outer/Inner", "Outer/Inner/Deep.md", "Outer/File.md", "Top.md"])
        XCTAssertEqual(tree.rows.map(\.depth), [0, 1, 2, 1, 0])

        tree.setExpandedFolders([inner])
        XCTAssertEqual(tree.rows.map(\.id), ["Outer", "Top.md"], "A folded folder hides what is open inside it.")

        tree.setExpandedFolders([outer, inner])
        tree.setChildren(try [entry("Outer/Inner/Deep.md"), entry("Outer/Inner/Deeper.md")], of: inner)
        XCTAssertEqual(tree.rows.map(\.id), ["Outer", "Outer/Inner", "Outer/Inner/Deep.md", "Outer/Inner/Deeper.md", "Outer/File.md", "Top.md"])

        tree.setRootEntries(try [entry("Before.md"), entry("Outer", isDirectory: true), entry("Top.md")])
        XCTAssertEqual(tree.rows.first?.id, "Before.md")
        XCTAssertEqual(tree.rows.count, 7)
    }

    func testTheContentsChangeTheirRowsOnlyWhenARowChanges() async throws {
        let contents = FileTreeContents(clock: LiveApplicationClock())
        let rootEntries = try root(fileCount: 3)
        contents.apply(rootEntries: rootEntries, expandedFolders: [])
        @MainActor final class RowChanges { var count = 0 }
        let rowChanges = RowChanges()
        withObservationTracking { _ = contents.rows } onChange: { MainActor.assumeIsolated { rowChanges.count += 1 } }

        contents.apply(rootEntries: rootEntries, expandedFolders: [try VaultPath("Folder")])
        XCTAssertEqual(rowChanges.count, 0, "Tapping a folder not listed yet redraws nothing.")
        contents.setChildren([], of: try VaultPath("Folder"))
        XCTAssertEqual(rowChanges.count, 0, "An empty folder's listing redraws nothing.")

        contents.setChildren(try [entry("Folder/A.md")], of: try VaultPath("Folder"))
        XCTAssertEqual(rowChanges.count, 1)
        XCTAssertEqual(contents.rows.count, rootEntries.count + 1)
    }

    func testTheContentsFollowTheWorkspace() async throws {
        let workspace = WorkspaceModel()
        let contents = FileTreeContents(clock: LiveApplicationClock())
        let following = Task { await contents.follow(rootEntries: { workspace.listings.rootEntries }, expandedFolders: { workspace.expandedFolders }) }
        defer { following.cancel() }
        workspace.listings.adoptRoot(try [entry("Folder", isDirectory: true), entry("Top.md")], listedAt: nil)
        try await waitUntil { contents.rows.count == 2 }
        contents.setChildren(try [entry("Folder/A.md")], of: try VaultPath("Folder"))
        XCTAssertEqual(contents.rows.count, 2)
        workspace.expandedFolders.insert(try VaultPath("Folder"))
        try await waitUntil { contents.rows.count == 3 }
    }

    /// 2026-12-22: the list scrolled to a revealed file ten times over a second, its row there or not. It waits for the row now.
    func testARevealWaitsForItsRowAndGivesUpWhenAFolderAboveItIsClosed() async throws {
        let contents = FileTreeContents(clock: LiveApplicationClock())
        let folder = try VaultPath("Folder"), file = try VaultPath("Folder/A.md")
        @MainActor final class OpenFolders { var paths: Set<VaultPath> = [] }
        let openFolders = OpenFolders()
        contents.apply(rootEntries: [try entry("Folder", isDirectory: true)], expandedFolders: [])
        let isShownWithItsFolderClosed = await contents.hasRow(for: file) { _ in openFolders.paths.contains(folder) }
        XCTAssertFalse(isShownWithItsFolderClosed, "No row is on its way.")

        openFolders.paths = [folder]
        contents.apply(rootEntries: [try entry("Folder", isDirectory: true)], expandedFolders: [folder])
        let reveal = Task { await contents.hasRow(for: file) { _ in openFolders.paths.contains(folder) } }
        await Task.yield()
        contents.setChildren(try [entry("Folder/A.md")], of: folder)
        let isShownOnceListed = await reveal.value
        XCTAssertTrue(isShownOnceListed, "The folder's listing brought the row.")

        let missingFile = try VaultPath("Folder/Missing.md")
        let cancelledReveal = Task { await contents.hasRow(for: missingFile) { _ in true } }
        cancelledReveal.cancel()
        let isShownAfterCancelling = await cancelledReveal.value
        XCTAssertFalse(isShownAfterCancelling, "Another reveal took its place.")
    }

    /// 2026-12-22: a folder's row lists it once it has been on screen, so a file in a folder far down the list was not reached.
    func testTheFoldersAboveARevealedFileAreListedWithoutTheirRowsOnScreen() async throws {
        let root = try TemporaryVault.make(prefix: "RevealedFolders", files: ["Far/Inner/Note.md": "Text.", "Near.md": "Text."], for: self).root
        let workspace = try IsolatedWorkspaceDevice.make(for: self).makeWorkspace()
        try await workspace.openFolderAsVault(root)
        let contents = workspace.fileTreeContents
        let note = try VaultPath("Far/Inner/Note.md")
        contents.apply(rootEntries: workspace.listings.rootEntries, expandedFolders: [try VaultPath("Far"), try VaultPath("Far/Inner")])
        XCTAssertFalse(contents.isShown(note), "Nothing listed the folders yet.")

        let isListed = await workspace.listFoldersInFileTree(above: note)

        XCTAssertTrue(isListed)
        XCTAssertTrue(contents.isShown(note), "The note's row is in the list.")
        let isMissingRootFileListed = await workspace.listFoldersInFileTree(above: try VaultPath("Gone.md"))
        XCTAssertFalse(isMissingRootFileListed, "The list waited for the row of a file that is gone, and jumped to one made later under its name.")
        let isMissingFileListed = await workspace.listFoldersInFileTree(above: try VaultPath("Far/Inner/Gone.md"))
        XCTAssertFalse(isMissingFileListed, "No row is on its way for a file that is not there.")
    }
}

/// HUNT-035: bases off screen are bounded by what they hold, and go on a memory warning.
@MainActor
final class EmbeddedBaseModelCacheBudgetTests: XCTestCase {
    private func makeModel(vault: URL) throws -> BaseDocumentModel {
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        return BaseDocumentModel(source: .inline("views:\n  - type: table\n    name: Table\n"), contextPath: try VaultPath("Note.md"), store: VaultStore(root: vault), index: index)
    }

    func testAMemoryWarningEmptiesTheCache() throws {
        let vault = try TemporaryVault.make(prefix: "BaseCacheVault", for: self).root
        let cache = EmbeddedBaseModelCache()
        let identity = EmbeddedBaseView.EmbedIdentity(source: .inline("views: []"), embeddingNote: try VaultPath("Note.md"), viewName: nil)
        _ = cache.model(for: identity) { (try? makeModel(vault: vault))! }
        XCTAssertEqual(cache.modelCount, 1)

        cache.removeAllModels()

        XCTAssertEqual(cache.modelCount, 0)
    }

    func testABaseOffScreenLetsGoOfItsLoadedRecords() async throws {
        let vault = try TemporaryVault.make(prefix: "BaseCacheVault", files: ["One.md": "text", "Two.md": "text"], for: self).root
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let model = BaseDocumentModel(source: .inline("views:\n  - type: table\n    name: Table\n"), contextPath: try VaultPath("Note.md"), store: VaultStore(root: vault), index: index)
        await model.reload()
        let heldWithRecords = model.estimatedHeldBytes
        XCTAssertGreaterThan(heldWithRecords, 0)

        model.releaseLoadedRecords()
        XCTAssertLessThan(model.estimatedHeldBytes, heldWithRecords)
        let resultRows = model.result?.groups.flatMap(\.rows).count
        XCTAssertEqual(resultRows, 2, "Its result stays, so it shows at once when it comes back.")

        await model.reload()
        XCTAssertLessThan(model.estimatedHeldBytes, heldWithRecords, "A run while off screen keeps no records.")
        model.startKeepingLoadedRecords()
        await model.reload()
        XCTAssertEqual(model.estimatedHeldBytes, heldWithRecords)
    }
}

/// HUNT-044: a note's links are looked up together.
final class ReadingViewLinkLookupTests: XCTestCase {
    func testALongNoteWithAThemeReadsTheIndexOnceForItsLinks() async throws {
        let vault = try TemporaryVault.make(prefix: "ReadingLinksVault", files: ["Folder/Target.md": "text"], for: self).root
        let index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let source = (0..<150).map { number in "Paragraph with [[Target]] and [[Missing \(number % 40)]].\n" }.joined(separator: "\n")
        var configuration = ReadingConfiguration()
        configuration.marksUnresolvedLinks = true
        let builder = ReadingViewBuilder()

        let build = try await builder.build(source: source, note: try VaultPath("Note.md"), root: vault, index: index, configuration: configuration)
        XCTAssertFalse(build.blocks.isEmpty)

        let reads = await builder.indexReadCount
        XCTAssertEqual(reads, 1, "One read for 41 distinct links written 300 times.")
    }
}

/// HUNT-046: the list of a long PDF's pages asks PDFKit only for the rows it shows.
@MainActor
final class PDFThumbnailListWorkTests: XCTestCase {
    private final class CountingPDFDocument: PDFDocument {
        var pageRequests = 0
        override func page(at index: Int) -> PDFPage? {
            pageRequests += 1
            return super.page(at: index)
        }
    }

    func testTheRowsOfAListAreKnownWithoutAskingForAnyPage() {
        let document = CountingPDFDocument()
        for pageIndex in 0..<20 { document.insert(PDFPage(), at: pageIndex) }
        document.pageRequests = 0

        let rows = PDFThumbnailListPage.rowIndices(of: document)

        XCTAssertEqual(rows, 0..<20)
        XCTAssertEqual(document.pageRequests, 0, "The list asked for every page each time its body ran.")
    }

    #if os(macOS)
    @MainActor @Observable final class ListState {
        var scrollTarget: Int?
        var pageListVersion = 0
        var indicesShown: Set<Int> = []
        var pagesShownAtFirstRow: [PDFPage] = []
    }

    /// A list of the page rows both thumbnail lists use, as they use it.
    private struct RowList: View {
        let document: PDFDocument
        let state: ListState

        var body: some View {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(PDFThumbnailListPage.rowIndices(of: document), id: \.self) { pageIndex in
                            PDFThumbnailListRow(document: document, pageIndex: pageIndex, pageListVersion: state.pageListVersion) { page in
                                Color.clear.frame(height: 200).onAppear {
                                    state.indicesShown.insert(pageIndex)
                                    if pageIndex == 0 { state.pagesShownAtFirstRow.append(page) }
                                }
                            } placeholder: {
                                Color.clear.frame(height: 200)
                            }
                        }
                    }
                }
                // In the middle, as the app's page list scrolls to the page in view.
                .onChange(of: state.scrollTarget) { if let target = state.scrollTarget { scrollProxy.scrollTo(target, anchor: .center) } }
            }
        }
    }

    private func show(_ list: RowList) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: list)
        window.showInvisibly()
        return window
    }

    /// `waitUntil`, with the window laid out and drawn before each check, as AppKit does between
    /// run-loop turns for a window on screen. The rows a scroll brings in appear in that pass, which
    /// AppKit need not run for an invisible test window: on GitHub's loaded runners a jump's row
    /// now and then did not appear in 20 seconds (3 of about 40 runs), where it takes 25 ms here.
    private func waitUntilLaidOut(_ window: NSWindow, _ description: String, file: StaticString = #filePath, line: UInt = #line,
                                  _ condition: () -> Bool) async throws {
        try await waitUntil(description, file: file, line: line) {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            return condition()
        }
    }

    func testJumpingInAListOf1000PagesAsksOnlyForThePagesItShows() async throws {
        let document = CountingPDFDocument()
        for pageIndex in 0..<1_000 { document.insert(PDFPage(), at: pageIndex) }
        document.pageRequests = 0
        let state = ListState()
        let window = show(RowList(document: document, state: state))
        defer { window.close() }

        try await waitUntilLaidOut(window, "the first row is shown") { state.indicesShown.contains(0) }
        XCTAssertLessThan(document.pageRequests, 12, "Opening the list asked for all 1,000, each time its body ran.")

        for target in [900, 950, 3] {
            document.pageRequests = 0
            // Rows shown before do not count: row 3 is on screen when the list opens.
            state.indicesShown = []
            state.scrollTarget = target
            try await waitUntilLaidOut(window, "row \(target) is shown") { state.indicesShown.contains(target) }
            XCTAssertLessThan(document.pageRequests, 12, "A jump to \(target) asked for 900 or more pages when each row asked as it was laid out.")
        }
    }

    func testThePageListOfALongPDFOpensAtThePageInViewDrawingOnlyWhatItShows() async throws {
        let location = try TemporaryVault.make(prefix: "LongPDF", for: self).root.appendingPathComponent("Textbook.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for _ in 0..<1_000 {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
        let session = try await PDFSession.open(location)
        XCTAssertEqual(session.pageCount, 1_000)
        session.currentPageIndex = 900
        let renderer = PDFThumbnailRenderer()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 210, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PDFPagesSidebar(session: session, commands: PDFPageCommands(session: session), renderer: renderer))
        window.showInvisibly()
        defer { window.close(); renderer.removeThumbnails() }

        let pageInView = try XCTUnwrap(session.document.page(at: 900))
        try await waitUntilLaidOut(window, "the page in view is drawn") { renderer.hasDrawn(pageInView) }
        XCTAssertLessThan(renderer.drawnPageCount, 12, "The rows on the way to the page are laid out, not drawn.")
    }

    func testARowFollowsThePageAtItsIndexWhenTheListChanges() async throws {
        let document = CountingPDFDocument()
        let pages = (0..<3).map { _ in PDFPage() }
        for (pageIndex, page) in pages.enumerated() { document.insert(page, at: pageIndex) }
        let state = ListState()
        let window = show(RowList(document: document, state: state))
        defer { window.close() }
        try await waitUntilLaidOut(window, "the first page is shown") { state.pagesShownAtFirstRow.last === pages[0] }

        document.removePage(at: 0)
        state.pageListVersion += 1

        try await waitUntilLaidOut(window, "the second page is shown at the first row") { state.pagesShownAtFirstRow.last === pages[1] }
    }
    #endif
}
