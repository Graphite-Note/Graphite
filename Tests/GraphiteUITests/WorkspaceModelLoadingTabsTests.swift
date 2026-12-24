/**
 * File: WorkspaceModelLoadingTabsTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Loading a file into a tab: the latest request wins, what the tab showed is saved first, a new tab comes to the front
 *              with its file, and a failure shows where the person looks.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteUI

/// Loading a file into a tab: the latest request wins, what the tab showed is saved before
/// it is replaced, and a failure shows where the person looks.
@MainActor
final class WorkspaceModelLoadingTabsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    func testOfTwoOverlappingLoadsIntoOneTabOnlyTheSecondsSessionIsInstalled() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["First.md": "First.", "Second.md": "Second."])
        let tabID = workspace.layout.activeTab.id

        let firstPath = try VaultPath("First.md"), secondPath = try VaultPath("Second.md")
        // Both are queued on the main actor before this test suspends, so the second begins before
        // the first, which waits for the store's read, can continue: however fast the read is.
        let first = Task { @MainActor in await workspace.load(firstPath, into: tabID, pdfPageIndex: nil, recordsHistory: true) }
        let second = Task { @MainActor in await workspace.load(secondPath, into: tabID, pdfPageIndex: nil, recordsHistory: true) }
        let didLoadFirst = await first.value
        let didLoadSecond = await second.value

        XCTAssertFalse(didLoadFirst, "The earlier request was replaced.")
        XCTAssertTrue(didLoadSecond)
        XCTAssertEqual(workspace.document(for: tabID).markdownSession?.path.rawValue, "Second.md")
        XCTAssertEqual(workspace.document(for: tabID).loadedPath?.rawValue, "Second.md")
        XCTAssertEqual(workspace.layout.tab(withID: tabID)?.path?.rawValue, "Second.md")
        XCTAssertFalse(workspace.document(for: tabID).isOpening)
    }

    /// Open in New Tab went to an empty tab first: the note slid away, "No file is open" and the file list showed, and
    /// then the new note slid in.
    func testAFileOpenedInANewTabComesToTheFrontOnlyOnceItIsThere() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Here.md": "Here.", "Linked.md": "Linked."])
        let shownTabID = try await testBed.open("Here.md", in: workspace)
        let linkedPath = try VaultPath("Linked.md")

        // Up to its first wait now, so the tabs are read while the file loads.
        let opening = Task.immediate { @MainActor in await workspace.open(linkedPath, placement: .newTab) }
        XCTAssertEqual(workspace.selection?.rawValue, "Here.md", "The note in front stays there meanwhile.")
        XCTAssertEqual(workspace.layout.activeTab.id, shownTabID)
        let openedTabID = await opening.value

        XCTAssertEqual(workspace.selection, linkedPath)
        XCTAssertEqual(workspace.layout.activeTab.id, openedTabID)
        XCTAssertEqual(workspace.layout.tab(withID: shownTabID)?.path?.rawValue, "Here.md")
        XCTAssertNil(workspace.documentsOnTheirWay.tabFilledBehindTheFront)
    }

    /// Beside a pinned tab the first file came forward, and the one tapped after it stayed behind.
    func testOfTwoFilesOpenedBesideAPinnedTabTheOneAskedForLastIsInFront() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Pinned.md": "Pinned.", "First.md": "First.", "Second.md": "Second."])
        let pinnedTabID = try await testBed.open("Pinned.md", in: workspace)
        workspace.layout.setPinned(true, tabID: pinnedTabID)
        let firstPath = try VaultPath("First.md"), secondPath = try VaultPath("Second.md")

        // Each runs up to its first wait, so the second is asked for while the first loads, whichever arrives first.
        let first = Task.immediate { @MainActor in await workspace.open(firstPath) }
        let second = Task.immediate { @MainActor in await workspace.open(secondPath) }
        XCTAssertEqual(workspace.layout.activeTab.id, pinnedTabID)
        _ = await first.value
        _ = await second.value

        XCTAssertEqual(workspace.selection, secondPath)
        XCTAssertEqual(workspace.layout.allTabs.compactMap { tab in tab.path?.rawValue }.sorted(), ["First.md", "Pinned.md", "Second.md"])
        XCTAssertNil(workspace.documentsOnTheirWay.tabFilledBehindTheFront)
    }

    func testATabChosenWhileAFileLoadsBehindStaysInFront() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Here.md": "Here.", "Chosen.md": "Chosen.", "Linked.md": "Linked."])
        let hereTabID = try await testBed.open("Here.md", in: workspace)
        let chosenTabID = await workspace.open(try VaultPath("Chosen.md"), placement: .newTab)
        workspace.activateTab(hereTabID)
        let linkedPath = try VaultPath("Linked.md")

        let opening = Task.immediate { @MainActor in await workspace.open(linkedPath, placement: .newTab) }
        workspace.activateTab(try XCTUnwrap(chosenTabID))
        _ = await opening.value

        XCTAssertEqual(workspace.layout.activeTab.id, chosenTabID)
        XCTAssertNotNil(workspace.layout.tabID(showing: linkedPath), "The file is in its own tab behind it.")
    }

    func testAFileThatCannotOpenInANewTabLeavesTheNoteInFront() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Here.md": "Here."])
        try await testBed.open("Here.md", in: workspace)

        _ = await workspace.open(try VaultPath("Missing.md"), placement: .newTab)

        XCTAssertEqual(workspace.selection?.rawValue, "Here.md")
        XCTAssertNil(workspace.documentsOnTheirWay.tabFilledBehindTheFront)
    }

    func testTheNoteATabShowedIsSavedWithAllItsChangesBeforeTheNewFileReplacesIt() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Old.md": "Old.", "New.md": "New."])
        let tabID = try await testBed.open("Old.md", in: workspace)
        try XCTUnwrap(workspace.markdownSession).text = "Old, edited."

        let didLoad = await workspace.load(try VaultPath("New.md"), into: tabID, pdfPageIndex: nil, recordsHistory: true)

        XCTAssertTrue(didLoad)
        XCTAssertEqual(try testBed.text(of: "Old.md", in: vault), "Old, edited.")
        XCTAssertEqual(workspace.document(for: tabID).markdownSession?.path.rawValue, "New.md")
    }

    func testTextTypedWhileTheNewFileLoadsIsSavedBeforeTheOldSessionGoes() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Old.md": "Old.", "New.md": "New."])
        let tabID = try await testBed.open("Old.md", in: workspace)
        let oldSession = try XCTUnwrap(workspace.markdownSession)

        let newPath = try VaultPath("New.md")
        // The load runs on the main actor up to its first wait (the save, or the store's read) and
        // resumes only when this test next waits, so the text is typed while New.md is read however
        // busy the machine is. (A yield gives no such order: the whole load could finish first.)
        let loading = Task.immediate { @MainActor in await workspace.load(newPath, into: tabID, pdfPageIndex: nil, recordsHistory: true) }
        oldSession.text = "Typed while New.md was read."
        _ = await loading.value

        XCTAssertEqual(try testBed.text(of: "Old.md", in: vault), "Typed while New.md was read.")
        XCTAssertEqual(workspace.document(for: tabID).markdownSession?.path.rawValue, "New.md")
    }

    func testAFileAnotherTabOpenedMeanwhileIsActivatedThereAndTheLoadingTabKeepsWhatItShowed() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Mine.md": "Mine.", "Contested.md": "Contested."])
        let loadingTabID = try await testBed.open("Mine.md", in: workspace)
        let otherTabID = workspace.layout.addTab()
        workspace.layout.focus(tabID: loadingTabID)

        let contestedPath = try VaultPath("Contested.md")
        // Up to its first wait now, as above, so the other tab shows the file while it is read.
        let loading = Task.immediate { @MainActor in await workspace.load(contestedPath, into: loadingTabID, pdfPageIndex: nil, recordsHistory: true) }
        // The other tab shows the file before the loading tab has swapped its session in.
        workspace.layout.show(contestedPath, inTab: otherTabID, recordsHistory: true)
        let didLoad = await loading.value

        XCTAssertFalse(didLoad)
        XCTAssertEqual(workspace.layout.tabID(showing: try VaultPath("Contested.md")), otherTabID)
        XCTAssertEqual(workspace.layout.activeTab.id, otherTabID, "The tab that has the file is activated.")
        XCTAssertEqual(workspace.document(for: loadingTabID).markdownSession?.path.rawValue, "Mine.md")
        XCTAssertEqual(workspace.layout.tab(withID: loadingTabID)?.path?.rawValue, "Mine.md")
    }

    func testBackPressedAgainBeforeTheFirstFileLoadedGoesBackTwoFilesInTheHistoryToo() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["First.md": "First.", "Second.md": "Second.", "Third.md": "Third."])
        for path in ["First.md", "Second.md", "Third.md"] { try await testBed.open(path, in: workspace) }

        // Each runs up to its first wait, so the second press comes while the first one's file is read.
        let firstPress = Task.immediate { @MainActor in await workspace.goBack() }
        let secondPress = Task.immediate { @MainActor in await workspace.goBack() }
        await firstPress.value
        await secondPress.value

        XCTAssertEqual(workspace.selection?.rawValue, "First.md")
        XCTAssertEqual(workspace.history.current?.rawValue, "First.md")
        XCTAssertFalse(workspace.history.canGoBack)
        await workspace.goForward()
        XCTAssertEqual(workspace.selection?.rawValue, "Second.md", "Forward skips no file.")
    }

    func testAFileOpenedWhileBackLoadsIsVisitedFromTheFileThatWasShown() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["First.md": "First.", "Second.md": "Second.", "Third.md": "Third."])
        for path in ["First.md", "Second.md"] { try await testBed.open(path, in: workspace) }
        let tabID = workspace.layout.activeTab.id
        let thirdPath = try VaultPath("Third.md")

        let press = Task.immediate { @MainActor in await workspace.goBack() }
        let opening = Task.immediate { @MainActor in await workspace.load(thirdPath, into: tabID, pdfPageIndex: nil, recordsHistory: true) }
        await press.value
        _ = await opening.value

        XCTAssertEqual(workspace.selection?.rawValue, "Third.md")
        XCTAssertEqual(workspace.history.entries.map(\.rawValue), ["First.md", "Second.md", "Third.md"])
        XCTAssertEqual(workspace.history.current?.rawValue, "Third.md")
    }

    func testAFileThatCannotBeOpenedRaisesAnAlertAndTheTabShowsTheFailure() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Note."])
        let tabID = workspace.layout.activeTab.id

        let didLoad = await workspace.load(try VaultPath("Gone.md"), into: tabID, pdfPageIndex: nil, recordsHistory: true)

        XCTAssertFalse(didLoad)
        XCTAssertEqual(workspace.document(for: tabID).loadFailure?.path.rawValue, "Gone.md")
        XCTAssertNotNil(workspace.errorMessage)
    }

    func testARestoredTabWhoseFileCannotBeOpenedShowsTheFailureInTheTabAndRaisesNoAlert() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "Note."])
        let tabID = workspace.layout.activeTab.id
        workspace.layout.show(try VaultPath("Gone.md"), inTab: tabID, recordsHistory: false)

        await workspace.loadDocumentIfNeeded(for: tabID)

        XCTAssertEqual(workspace.document(for: tabID).loadFailure?.path.rawValue, "Gone.md")
        XCTAssertNil(workspace.errorMessage, "An alert for every restored tab would pile up.")
        XCTAssertFalse(workspace.document(for: tabID).isOpening)
    }

    func testAPasswordProtectedPDFAsksInItsTabKeepingThePageAskedForAndNoAlert() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Note.md": "Note."])
        let protectedLocation = vault.appendingPathComponent("Locked.pdf")
        let document = PDFDocument()
        for pageIndex in 0..<3 { document.insert(PDFPage(), at: pageIndex) }
        XCTAssertTrue(document.write(to: protectedLocation, withOptions: [.userPasswordOption: "open sesame", .ownerPasswordOption: "owner secret"]))
        let tabID = workspace.layout.activeTab.id

        let didLoad = await workspace.load(try VaultPath("Locked.pdf"), into: tabID, pdfPageIndex: 2, recordsHistory: true)

        XCTAssertFalse(didLoad)
        let failure = try XCTUnwrap(workspace.document(for: tabID).loadFailure)
        XCTAssertTrue(failure.needsPassword)
        XCTAssertEqual(failure.requestedPageIndex, 2)
        XCTAssertEqual(workspace.layout.tab(withID: tabID)?.path?.rawValue, "Locked.pdf", "The tab shows the PDF's name while it asks.")
        XCTAssertNil(workspace.errorMessage)

        await workspace.unlockPDF(inTab: tabID, password: "wrong")
        let stillAsking = try XCTUnwrap(workspace.document(for: tabID).loadFailure)
        XCTAssertTrue(stillAsking.needsPassword)
        XCTAssertEqual(stillAsking.requestedPageIndex, 2, "A wrong password keeps the requested page.")
        XCTAssertNil(workspace.pdfPasswords[try VaultPath("Locked.pdf")], "A wrong password is not kept.")

        await workspace.unlockPDF(inTab: tabID, password: "open sesame")
        XCTAssertNil(workspace.document(for: tabID).loadFailure)
        XCTAssertEqual(workspace.document(for: tabID).pdfSession?.currentPageIndex, 2)
    }
}
