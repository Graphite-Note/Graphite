import XCTest
import GraphiteCore
import GraphiteIndex
import GraphitePostgreSQLMirror
@testable import GraphiteApple
@testable import GraphiteUI
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

/// What quitting and closing a window do with several windows open: quitting saves every
/// window, and a closed window's edits that cannot be saved in place are kept in a copy.
@MainActor
final class WindowLifecycleTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var processServices: ProcessServices!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        processServices = device.makeServices()
    }

    private func makeVault(note: String) throws -> URL {
        let vault = try TemporaryVault.make(prefix: "WindowVault", for: self).root.resolvingSymlinksInPath()
        let location = vault.appendingPathComponent(note)
        try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Saved text.".utf8).write(to: location)
        return vault
    }

    private func window(showing note: String, in vault: URL) async throws -> (WorkspaceModel, MarkdownSession) {
        let window = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await window.openFolderAsVault(vault)
        await window.open(try VaultPath(note))
        return (window, try XCTUnwrap(window.markdownSession))
    }

    func testQuittingSavesTheDocumentsOfEveryWindow() async throws {
        let firstVault = try makeVault(note: "First.md")
        let secondVault = try makeVault(note: "Second.md")
        // The windows' scenes hold their workspaces; the list of windows holds them weakly.
        let (firstWindow, firstNote) = try await window(showing: "First.md", in: firstVault)
        let (secondWindow, secondNote) = try await window(showing: "Second.md", in: secondVault)
        firstNote.text = "Typed in the first window."
        secondNote.text = "Typed in the second window."

        XCTAssertEqual(processServices.openWindows.all.count, 2)
        for openWindow in processServices.openWindows.all { try await openWindow.saveOpenDocuments() }

        XCTAssertEqual(try String(contentsOf: firstVault.appendingPathComponent("First.md"), encoding: .utf8), "Typed in the first window.")
        XCTAssertEqual(try String(contentsOf: secondVault.appendingPathComponent("Second.md"), encoding: .utf8), "Typed in the second window.")
        withExtendedLifetime((firstWindow, secondWindow)) {}
    }

    func testAClosedWindowsEditsThatConflictAreKeptInACopy() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let (closingWindow, note) = try await window(showing: "Lecture.md", in: vault)
        note.text = "Typed before closing."
        // Another app changes the note meanwhile, so the save in place is refused.
        try Data("Changed in another app.".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        await note.checkExternalChange()
        XCTAssertTrue(note.hasExternalConflict)

        let outcome = await closingWindow.saveBeforeWindowCloses()
        closingWindow.windowDidClose()

        XCTAssertEqual(outcome.copied, ["Lecture Graphite edits.md"])
        XCTAssertEqual(outcome.notCopied, [])
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Lecture Graphite edits.md"), encoding: .utf8), "Typed before closing.")
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Lecture.md"), encoding: .utf8), "Changed in another app.")
        XCTAssertTrue(processServices.openWindows.all.isEmpty)
    }

    /// The vault takes no file and the Mac's own disk no draft, as when both are one full disk: the text went with the window.
    func testAClosedWindowsTextThatNothingTakesIsKeptUntilItCanBeSaved() async throws {
        let vault = try makeVault(note: "Course/Lecture.md")
        let folder = vault.appendingPathComponent("Course")
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let clock = ManualClock()
        let closingWindow = WorkspaceModel(processServices: processServices, clock: clock)
        try await closingWindow.openFolderAsVault(vault)
        await closingWindow.open(try VaultPath("Course/Lecture.md"))
        let note = try XCTUnwrap(closingWindow.markdownSession)
        // A file where the drafts' folder would be made.
        let draftsFolder = processServices.unsavedDrafts.directory
        try? FileManager.default.removeItem(at: draftsFolder) // None was made yet, which is as good.
        try FileManager.default.createDirectory(at: draftsFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: draftsFolder)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        note.text = "Typed before closing."

        let outcome = await closingWindow.saveBeforeWindowCloses()
        XCTAssertEqual(outcome.notCopied, ["Lecture.md"])
        let isKept = await closingWindow.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: true)
        XCTAssertFalse(isKept)
        XCTAssertEqual(closingWindow.lossesByQuittingNow(), ["What you last typed in “Lecture.md”."])
        XCTAssertTrue(closingWindow.openWindow.isClosed, "What quitting says is shown elsewhere.")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        let keeping = Task { await closingWindow.keepUnsavedDocumentsOfClosedWindow() }
        try await waitUntil("the text to be saved") {
            clock.advance(by: .seconds(2))
            return !note.hasUnsavedChanges
        }
        await keeping.value
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Lecture.md"), encoding: .utf8), "Typed before closing.")
    }

    func testAClosedWindowNoLongerLooksForVideosOrTriesItsDatabaseAgain() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let (closingWindow, _) = try await window(showing: "Lecture.md", in: vault)
        let index = try VaultIndex(databaseURL: try TemporaryVault.make(prefix: "MirrorIndex", for: self).root.appendingPathComponent("index.sqlite"))
        let closedPort = PostgreSQLMirrorConfiguration(host: "127.0.0.1", port: 1, databaseName: "graphite", userName: "graphite",
                                                       schemaName: "graphite", transportSecurity: .off)
        closingWindow.postgreSQLMirror.readPassword = { "unused" }
        closingWindow.postgreSQLMirror.copyNow(PostgreSQLMirrorSource(vaultName: "Closing", index: index, store: VaultStore(root: vault),
                                                                      vaultRoot: vault, configuration: closedPort))
        try await waitUntil("the copy to fail") { closingWindow.postgreSQLMirror.isRetryScheduled }
        let videoOffloadPasses = Task {}
        closingWindow.videoOffloadPasses = videoOffloadPasses

        closingWindow.windowDidClose()

        XCTAssertFalse(closingWindow.postgreSQLMirror.isRetryScheduled)
        XCTAssertNil(closingWindow.videoOffloadPasses)
    }

    /// The switch is shared by the windows, and what it starts and ends runs in each of them (HUNT-618): turned off in one
    /// window, the PostgreSQL Mirror no longer tries its database again in the other.
    func testACorePluginTurnedOffInOneWindowEndsInTheOtherToo() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let (settingsWindow, _) = try await window(showing: "Lecture.md", in: vault)
        let (otherWindow, _) = try await window(showing: "Second.md", in: try makeVault(note: "Second.md"))
        let index = try VaultIndex(databaseURL: try TemporaryVault.make(prefix: "MirrorIndex", for: self).root.appendingPathComponent("index.sqlite"))
        let closedPort = PostgreSQLMirrorConfiguration(host: "127.0.0.1", port: 1, databaseName: "graphite", userName: "graphite",
                                                       schemaName: "graphite", transportSecurity: .off)
        otherWindow.postgreSQLMirror.readPassword = { "unused" }
        otherWindow.postgreSQLMirror.copyNow(PostgreSQLMirrorSource(vaultName: "Other", index: index, store: VaultStore(root: vault),
                                                                    vaultRoot: vault, configuration: closedPort))
        try await waitUntil("the copy to fail") { otherWindow.postgreSQLMirror.isRetryScheduled }

        settingsWindow.setCorePluginEnabled(.postgreSQLMirror, false)

        XCTAssertFalse(otherWindow.postgreSQLMirror.isRetryScheduled)
    }

    /// A lecture's sound that could not be saved is told of as the notes' edits are. Nothing is recorded or played: the window is
    /// given a file that is no sound, so it cannot be saved as one.
    func testWhatAWindowCouldNotSaveAsItClosedIsSaidInAnotherWindow() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let (closingWindow, _) = try await window(showing: "Lecture.md", in: vault)
        let unreadableSound = try TemporaryVault.make(prefix: "UnreadableSound", for: self).root.appendingPathComponent("lecture.m4a")
        try Data("not audio".utf8).write(to: unreadableSound)
        closingWindow.recording.finalizationTimeout = .zero
        closingWindow.recording.adoptRecording(at: unreadableSound, destination: vault.appendingPathComponent("Lecture.m4a"), state: .recording)

        let outcome = await closingWindow.saveBeforeWindowCloses()

        XCTAssertEqual(closingWindow.recording.recoveryURL, unreadableSound)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unreadableSound.path), "What was recorded is kept.")
        let problem = GraphiteWindowScene.closingProblem(copied: outcome.copied, notCopied: outcome.notCopied,
                                                         keepsUnsavedRecording: closingWindow.recording.recoveryURL != nil)
        XCTAssertEqual(problem?.contains("recording"), true, problem ?? "Nothing is said.")
        XCTAssertNil(GraphiteWindowScene.closingProblem(copied: [], notCopied: [], keepsUnsavedRecording: false))
    }

    func testAWindowClosedWhileItsVaultOpensLetsGoOfTheVault() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let closingWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        var hasOpened = false
        let opening = Task { @MainActor in
            defer { hasOpened = true }
            try await closingWindow.openFolderAsVault(vault)
        }
        while closingWindow.store == nil, !hasOpened { await Task.yield() }
        XCTAssertFalse(hasOpened, "The window closes while the vault's settings are read.")

        closingWindow.windowDidClose()
        try await opening.value

        let vaultIdentifier = try XCTUnwrap(closingWindow.currentVaultIdentifier)
        XCTAssertFalse(processServices.vaultIndexes.isOpen(vaultIdentifier), "No window has the vault open.")
        XCTAssertNil(closingWindow.videoOffloadPasses)
    }

    func testNewWindowContentOpensTheVaultWithAnEmptyTabAndKeepsTheVaultsTabs() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let (firstWindow, _) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)
        let secondWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())

        await secondWindow.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)

        XCTAssertEqual(secondWindow.currentVaultIdentifier, vaultIdentifier)
        XCTAssertNil(secondWindow.selection, "A new window starts with an empty tab.")
        XCTAssertEqual(firstWindow.selection, try VaultPath("Lecture.md"))
        let laterLaunch = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await laterLaunch.openVaultOfWindow(vaultIdentifier, tabs: .vaultsLast, showing: nil)
        XCTAssertEqual(laterLaunch.selection, try VaultPath("Lecture.md"), "The vault's remembered tabs were not replaced by the empty window's.")
    }

    /// With Open Daily Note on Startup, today's note opens with the vault's first window only.
    func testTheDailyNoteOnStartupOpensInTheVaultsFirstWindowOnly() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let settingsFolder = vault.appendingPathComponent(".obsidian")
        try FileManager.default.createDirectory(at: settingsFolder, withIntermediateDirectories: true)
        try Data(#"{"folder": "", "autorun": true}"#.utf8).write(to: settingsFolder.appendingPathComponent("daily-notes.json"))
        let firstWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await firstWindow.openFolderAsVault(vault)
        XCTAssertNotNil(firstWindow.selection, "Today's note opened with the vault.")
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)

        let emptyWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await emptyWindow.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: nil)
        let windowOnAFile = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await windowOnAFile.openVaultOfWindow(vaultIdentifier, tabs: .none, showing: try VaultPath("Lecture.md"))

        XCTAssertNil(emptyWindow.selection, "New Window starts with an empty tab.")
        XCTAssertEqual(windowOnAFile.selection, try VaultPath("Lecture.md"))
        XCTAssertFalse(windowOnAFile.layout.activeTab.history.canGoBack, "Back does not lead to a daily note nobody opened there.")
        withExtendedLifetime(firstWindow) {}
    }

    func testEachWindowRestoresItsOwnTabsAfterARelaunch() async throws {
        let vault = try makeVault(note: "Lecture.md")
        try Data("other".utf8).write(to: vault.appendingPathComponent("Exercises.md"))
        let (firstWindow, _) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)
        let firstWindowsTabs = try XCTUnwrap(firstWindow.windowTabsToKeep())
        // A second window on the vault, left later, is what the device remembers for the vault.
        let (secondWindow, _) = try await window(showing: "Exercises.md", in: vault)
        XCTAssertNotNil(secondWindow.windowTabsToKeep())

        let relaunchedFirstWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        let keptTabs = try XCTUnwrap(WindowTabs.layout(in: firstWindowsTabs, forVault: vaultIdentifier))
        await relaunchedFirstWindow.openVaultOfWindow(vaultIdentifier, tabs: .window(keptTabs), showing: nil)

        XCTAssertEqual(relaunchedFirstWindow.selection, try VaultPath("Lecture.md"), "The first window's own tabs, not the vault's last ones.")
        XCTAssertNil(WindowTabs.layout(in: firstWindowsTabs, forVault: UUID()), "Tabs kept for another vault are not shown.")
        withExtendedLifetime((firstWindow, secondWindow)) {}
    }

    /// With the disk of its vault not attached at one launch, a window forgot the vault: at the next it showed the vault
    /// used last, a second time beside that vault's own window.
    func testAWindowWhoseVaultCouldNotOpenAtOneLaunchShowsItsOwnTabsAtTheNext() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let (firstWindow, _) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)
        let keptTabs = try XCTUnwrap(firstWindow.windowTabsToKeep())
        let (otherWindow, _) = try await window(showing: "Other.md", in: try makeVault(note: "Other.md"))
        firstWindow.windowDidClose()
        // Out of reach, as on a disk that is not attached: a folder only renamed would be found by its bookmark.
        let setAside = try TemporaryVault.make(prefix: "SetAside", for: self).root.appendingPathComponent("Lecture.md")
        try FileManager.default.moveItem(at: vault.appendingPathComponent("Lecture.md"), to: setAside)
        try FileManager.default.removeItem(at: vault)

        let contentOfWindow = GraphiteWindowContent(vaultIdentifier: vaultIdentifier)
        let launchWithoutTheDisk = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await launchWithoutTheDisk.openVaultOfWindow(vaultIdentifier, tabs: contentOfWindow.tabsToRestore(keptTabs: keptTabs), showing: nil)
        XCTAssertNil(launchWithoutTheDisk.currentVaultIdentifier)
        XCTAssertNotNil(launchWithoutTheDisk.errorMessage, "The window says why it shows no vault.")
        let keptContent = GraphiteWindowContent.kept(afterOpening: contentOfWindow, shownVault: launchWithoutTheDisk.currentVaultIdentifier)
        XCTAssertNotEqual(keptContent, contentOfWindow, "A window asked for on that vault opens, rather than bring this one forward.")

        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: setAside, to: vault.appendingPathComponent("Lecture.md"))
        let contentRead = try JSONDecoder().decode(GraphiteWindowContent.self, from: JSONEncoder().encode(keptContent))
        let nextLaunch = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        await nextLaunch.openVaultOfWindow(try XCTUnwrap(contentRead.vaultIdentifier), tabs: contentRead.tabsToRestore(keptTabs: keptTabs),
                                           showing: contentRead.file)
        XCTAssertEqual(nextLaunch.currentVaultIdentifier, vaultIdentifier)
        XCTAssertEqual(nextLaunch.selection, try VaultPath("Lecture.md"))
        XCTAssertEqual(GraphiteWindowContent.kept(afterOpening: contentRead, shownVault: vaultIdentifier), contentOfWindow)
        withExtendedLifetime(otherWindow) {}
    }

    func testWindowContentKeptByAnEarlierVersionIsStillRead() throws {
        let vaultIdentifier = UUID()
        let content = try JSONDecoder().decode(GraphiteWindowContent.self,
                                               from: Data(#"{"vaultIdentifier":"\#(vaultIdentifier.uuidString)","opensFreshTabs":false}"#.utf8))
        XCTAssertEqual(content, GraphiteWindowContent(vaultIdentifier: vaultIdentifier))
    }

    /// A relaunched window that reopens its vault never shows the vault with one empty tab
    /// before the vault's tabs: the documents column shows its progress view until the tabs
    /// are laid out (seen on the physical iPad, 2026-12-18: "No file is open" flashed up).
    func testAReopenedVaultIsNeverShownWithoutItsTabs() async throws {
        let vault = try makeVault(note: "Lecture.md")
        let (firstWindow, _) = try await window(showing: "Lecture.md", in: vault)
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)
        let relaunchedWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        var hasOpened = false
        let opening = Task { @MainActor in
            await relaunchedWindow.openVaultOfWindow(vaultIdentifier, tabs: .vaultsLast, showing: nil)
            hasOpened = true
        }

        // The opening waits for the vault's settings off the main actor; every turn of it
        // in between is a moment the window could draw.
        var sawTabsBeingLaidOut = false
        var sawVaultWithoutItsTabs = false
        while !hasOpened {
            if relaunchedWindow.store != nil {
                if relaunchedWindow.isLayingOutVaultTabs { sawTabsBeingLaidOut = true }
                else if relaunchedWindow.selection == nil { sawVaultWithoutItsTabs = true }
            }
            await Task.yield()
        }
        await opening.value

        XCTAssertTrue(sawTabsBeingLaidOut, "The window was seen while its vault's settings were read.")
        XCTAssertFalse(sawVaultWithoutItsTabs, "The vault showed with no tab before its tabs came back.")
        XCTAssertFalse(relaunchedWindow.isLayingOutVaultTabs)
        XCTAssertEqual(relaunchedWindow.selection, try VaultPath("Lecture.md"))
        withExtendedLifetime(firstWindow) {}
    }

    /// The sidebar shows which note is open after a relaunch, though its folder was closed, and nothing it had is moved:
    /// neither the panel shown nor a hidden sidebar.
    func testAReopenedVaultOpensTheFoldersAboveItsNoteAndLeavesTheSidebarAsItWas() async throws {
        let vault = try makeVault(note: "Course/Week 1/Lecture.md")
        let (firstWindow, _) = try await window(showing: "Course/Week 1/Lecture.md", in: vault)
        firstWindow.collapseAllFolders()
        firstWindow.showSidebarPanel(.bookmarks)
        let vaultIdentifier = try XCTUnwrap(firstWindow.currentVaultIdentifier)
        let relaunchedWindow = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())

        await relaunchedWindow.openVaultOfWindow(vaultIdentifier, tabs: .vaultsLast, showing: nil)

        XCTAssertEqual(relaunchedWindow.expandedFolders, [try VaultPath("Course"), try VaultPath("Course/Week 1")])
        let request = try XCTUnwrap(relaunchedWindow.fileRevealRequest, "The list scrolls to the note.")
        XCTAssertEqual(request.path, try VaultPath("Course/Week 1/Lecture.md"))
        XCTAssertFalse(request.showsHiddenSidebar)
        XCTAssertEqual(relaunchedWindow.sidePanels.sidebarPanel, .bookmarks)
        withExtendedLifetime(firstWindow) {}
    }
}
