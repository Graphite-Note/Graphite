/**
 * File: OpenedFileImportTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Files opened in Graphite from another app, as the scene's open-URL handler hands them over: copied and
 *              converted into the open vault, ZIP archives unpacked with their folders, and the vault opened or
 *              asked for when none is open.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteApple
import GraphiteFixtures
@testable import GraphiteUI
import GraphiteTestSupport

/// A file another app opens in Graphite (the share sheet's Open in, Files, AirDrop, the Finder's Open With, a drop on
/// the Dock icon) reaches the scene's `onOpenURL` as a file URL, which hands it to `WorkspaceModel.handle(_:)` as it
/// hands a `graphite://` link; these tests start there.
@MainActor
final class OpenedFileImportTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var outside: URL!
    private var vaultsFolder: URL!

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        outside = try TemporaryVault.make(prefix: "OpenedFileSources", for: self).root
        vaultsFolder = try TemporaryVault.make(prefix: "OpenedFileVaults", for: self).root
    }

    private func makeVault(named name: String, files: [String: String] = [:]) throws -> URL {
        let vault = vaultsFolder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        for (path, contents) in files {
            let location = vault.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: location)
        }
        return vault
    }

    private func workspace(openOn vault: URL) async throws -> WorkspaceModel {
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        return workspace
    }

    private func outsideFile(_ name: String, contents: String) throws -> URL {
        let location = outside.appendingPathComponent(name)
        try Data(contents.utf8).write(to: location)
        return location
    }

    private func notebookBytes(_ name: String = "Synthetic lecture.goodnotes") throws -> Data {
        try Data(contentsOf: FixtureFolders.syntheticNotebooks.appendingPathComponent(name))
    }

    private func archive(_ name: String, _ entries: [(name: String, contents: Data)]) throws -> URL {
        let location = outside.appendingPathComponent(name)
        try StoredZipArchive.write(entries, to: location)
        return location
    }

    /// `graphite://open?path=`, a link by the file's full path.
    private func openingLink(toFileAt fileSystemPath: String) throws -> URL {
        var components = URLComponents()
        components.scheme = "graphite"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "path", value: fileSystemPath)]
        return try XCTUnwrap(components.url)
    }

    private func waitForNotebookImport(in workspace: WorkspaceModel) async throws -> NotebookImportSummary {
        try await waitUntil("the notebook import has ended", timeoutSeconds: 60) {
            if case .finished = workspace.notebookImport?.state { true } else { false }
        }
        var summary: NotebookImportSummary?
        if case .finished(let finished)? = workspace.notebookImport?.state { summary = finished }
        workspace.endNotebookImport()
        return try XCTUnwrap(summary, "The import ended with its summary.")
    }

    private func exists(_ path: String, in vault: URL) -> Bool {
        FileManager.default.fileExists(atPath: vault.appendingPathComponent(path).path)
    }

    // MARK: Into the open vault

    func testAnOpenedMarkdownFileIsCopiedIntoTheVaultAndOpenedAndTheOriginalIsKept() async throws {
        let vault = try makeVault(named: "Physics", files: ["Existing.md": "x"])
        let workspace = try await workspace(openOn: vault)
        let opened = try outsideFile("Waves.md", contents: "# Waves")

        await workspace.handle(opened)

        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Waves.md"), encoding: .utf8), "# Waves")
        XCTAssertEqual(workspace.selection?.rawValue, "Waves.md", "A single file copied is shown.")
        XCTAssertEqual(try String(contentsOf: opened, encoding: .utf8), "# Waves", "The original is only read.")
        XCTAssertNil(workspace.errorMessage)
    }

    func testAnOpenedTextFileBecomesANoteAndANameTakenGetsAFreeOne() async throws {
        let vault = try makeVault(named: "Physics", files: ["Lab.md": "existing"])
        let workspace = try await workspace(openOn: vault)

        await workspace.handle(try outsideFile("Lab.txt", contents: "measured"))

        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Lab 1.md"), encoding: .utf8), "measured")
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Lab.md"), encoding: .utf8), "existing")
    }

    func testAnOpenedGoodnotesNotebookIsConvertedIntoAPDF() async throws {
        let vault = try makeVault(named: "Physics")
        let workspace = try await workspace(openOn: vault)
        let notebook = outside.appendingPathComponent("Synthetic lecture.goodnotes")
        try notebookBytes().write(to: notebook)

        await workspace.handle(notebook)
        let summary = try await waitForNotebookImport(in: workspace)

        XCTAssertEqual(summary.outcomes.compactMap(\.importedNotebook?.pdf.rawValue), ["Synthetic lecture.pdf"])
        XCTAssertTrue(exists("Synthetic lecture.pdf", in: vault))
        XCTAssertFalse(exists("Synthetic lecture.goodnotes", in: vault), "The notebook is converted, not copied.")
    }

    func testAFileAlreadyInTheOpenVaultIsShownNotCopiedAgain() async throws {
        let vault = try makeVault(named: "Physics", files: ["Inside.md": "x"])
        let workspace = try await workspace(openOn: vault)

        await workspace.handle(vault.appendingPathComponent("Inside.md"))

        XCTAssertEqual(workspace.selection?.rawValue, "Inside.md")
        XCTAssertFalse(exists("Inside 1.md", in: vault))
    }

    func testAFileOfAnotherKnownVaultOpensInThatVaultAndIsNotCopied() async throws {
        let physics = try makeVault(named: "Physics", files: ["Waves.md": "# Waves"])
        let chemistry = try makeVault(named: "Chemistry", files: ["Acids.md": "# Acids"])
        let workspace = try await workspace(openOn: physics)
        try await workspace.openFolderAsVault(chemistry)

        await workspace.handle(physics.appendingPathComponent("Waves.md"))

        XCTAssertEqual(workspace.title, "Physics")
        XCTAssertEqual(workspace.selection?.rawValue, "Waves.md")
        XCTAssertFalse(exists("Waves.md", in: chemistry), "What is written next would go into the copy.")
        XCTAssertNil(workspace.errorMessage)
    }

    func testWithNoVaultOpenAFileOfAKnownVaultOpensItWithoutAQuestion() async throws {
        let physics = try makeVault(named: "Physics", files: ["Waves.md": "# Waves"])
        let first = try await workspace(openOn: physics)
        try await first.openFolderAsVault(try makeVault(named: "Chemistry"))
        let later = device.makeWorkspace()

        await later.handle(physics.appendingPathComponent("Waves.md"))

        XCTAssertNil(later.openedFilesAwaitingVault)
        XCTAssertEqual(later.title, "Physics")
        XCTAssertEqual(later.selection?.rawValue, "Waves.md")
        XCTAssertFalse(exists("Waves 1.md", in: physics))
    }

    /// Files opened together arrive at once: of three, for two vaults, the second was given up with a word about another
    /// vault chosen meanwhile.
    func testFilesOfTwoVaultsOpenedTogetherAreEachShownInTheirOwn() async throws {
        let physics = try makeVault(named: "Physics", files: ["Waves.md": "x"])
        let chemistry = try makeVault(named: "Chemistry", files: ["Acids.md": "x", "Bases.md": "x"])
        let workspace = try await workspace(openOn: physics)
        try await workspace.openFolderAsVault(chemistry)
        try await workspace.openFolderAsVault(try makeVault(named: "Biology"))

        let files = [chemistry.appendingPathComponent("Acids.md"), physics.appendingPathComponent("Waves.md"), chemistry.appendingPathComponent("Bases.md")]
        for opening in files.map({ file in Task { await workspace.handle(file) } }) { await opening.value }

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(workspace.title, "Chemistry")
        XCTAssertEqual(workspace.selection?.rawValue, "Bases.md")
        try await workspace.openFolderAsVault(physics)
        XCTAssertEqual(workspace.selection?.rawValue, "Waves.md", "The file opened between them was shown in its vault.")
    }

    func testAFileOfAVaultRenamedWhileItWasClosedIsStillItsFile() async throws {
        let physics = try makeVault(named: "Physics", files: ["Waves.md": "# Waves"])
        let workspace = try await workspace(openOn: physics)
        let chemistry = try makeVault(named: "Chemistry")
        try await workspace.openFolderAsVault(chemistry)
        let renamed = vaultsFolder.appendingPathComponent("Physics 2026", isDirectory: true)
        try FileManager.default.moveItem(at: physics, to: renamed)

        await workspace.handle(renamed.appendingPathComponent("Waves.md"))

        XCTAssertEqual(workspace.title, "Physics 2026")
        XCTAssertEqual(workspace.selection?.rawValue, "Waves.md")
        XCTAssertFalse(exists("Waves.md", in: chemistry))
    }

    /// macOS finds a vault's folder by its place first: a folder put there, as one restored from a backup, is the vault from
    /// then on. The file opened is the one shown, not the one of that name in the folder moved away.
    func testAFileOfAFolderPutInAVaultsPlaceIsTheOneShown() async throws {
        let physics = try makeVault(named: "Physics", files: ["Waves.md": "the vault's"])
        let workspace = try await workspace(openOn: physics)
        let chemistry = try makeVault(named: "Chemistry")
        try await workspace.openFolderAsVault(chemistry)
        try FileManager.default.moveItem(at: physics, to: vaultsFolder.appendingPathComponent("Old Physics", isDirectory: true))
        let replacement = try makeVault(named: "Physics", files: ["Waves.md": "another file"])

        await workspace.handle(replacement.appendingPathComponent("Waves.md"))

        XCTAssertEqual(workspace.title, "Physics")
        XCTAssertEqual(workspace.markdownSession?.text, "another file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: chemistry.appendingPathComponent("Waves.md").path))
    }

    /// Graphite's own Documents folder can be a vault, and iOS leaves a shared file in the Inbox inside it.
    func testACopyHandedOverInsideAKnownVaultIsImportedAndTheInboxCleared() async throws {
        let documents = try makeVault(named: "Documents", files: ["Inbox/Handout.md": "shared"])
        let workspace = try await workspace(openOn: documents)
        let physics = try makeVault(named: "Physics")
        try await workspace.openFolderAsVault(physics)

        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true)
        await workspace.importOpenedFile(inbox.appendingPathComponent("Handout.md"), inboxFolder: inbox)

        XCTAssertEqual(workspace.title, "Physics", "The vault in front takes a shared file.")
        XCTAssertEqual(try String(contentsOf: physics.appendingPathComponent("Handout.md"), encoding: .utf8), "shared")
        XCTAssertFalse(exists("Inbox/Handout.md", in: documents))
    }

    // MARK: A vault inside the open one

    /// `Archive` open in the only window, with the known vault `Lab` inside it.
    private func makeWindowOnTheOuterVault() async throws -> (window: WorkspaceModel, services: ProcessServices, lab: URL) {
        let archive = try makeVault(named: "Archive", files: ["Index.md": "x"])
        let lab = try makeVault(named: "Archive/Lab", files: ["Results.md": "x", "Methods.md": "x", "Before.md": "x"])
        let services = device.makeServices()
        let window = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        try await window.openFolderAsVault(lab)
        await window.open(try VaultPath("Before.md"))
        try await window.openFolderAsVault(archive)
        await window.open(try VaultPath("Index.md"))
        return (window, services, lab)
    }

    /// The file was shown in the vault around its own, where the links and settings of its vault do not count.
    func testFilesOfAVaultInsideTheOpenOneGetOneWindowOfTheirVault() async throws {
        let (window, services, lab) = try await makeWindowOnTheOuterVault()
        let openings = [lab.appendingPathComponent("Results.md"), lab.appendingPathComponent("Methods.md")].map { file in Task { await window.handle(file) } }

        // The window's scene opens the window asked for, which restores its vault as `GraphiteRootView` does.
        try await waitUntil("a window is asked for") { window.newWindowRequest != nil }
        let request = try XCTUnwrap(window.newWindowRequest)
        window.newWindowRequest = nil
        let labWindow = WorkspaceModel(processServices: services, clock: LiveApplicationClock())
        labWindow.openWindow.bringToFront = {}
        await labWindow.openVaultOfWindow(try XCTUnwrap(request.vaultIdentifier), tabs: .vaultsLast, showing: request.file)
        for opening in openings { await opening.value }

        XCTAssertEqual(labWindow.title, "Lab")
        XCTAssertEqual(labWindow.selection?.rawValue, "Methods.md")
        XCTAssertNil(window.newWindowRequest, "The second file went to the window of the first.")
        XCTAssertEqual(window.title, "Archive")
        XCTAssertEqual(window.selection?.rawValue, "Index.md", "The window with the outer vault stays as it is.")
        XCTAssertNil(window.errorMessage)
    }

    func testAFileOfAnInnerVaultThatATabShowsIsNotOpenedTwice() async throws {
        let (window, _, lab) = try await makeWindowOnTheOuterVault()
        await window.open(try VaultPath("Lab/Results.md"))
        await window.open(try VaultPath("Index.md"), placement: .newTab)

        await window.handle(lab.appendingPathComponent("Results.md"))

        XCTAssertNil(window.newWindowRequest)
        XCTAssertEqual(window.selection?.rawValue, "Lab/Results.md")
    }

    /// No window came, as when the vault's folder cannot be read: the file is shown where it can be.
    func testAFileOfAnInnerVaultWhoseWindowDoesNotComeIsShownInTheOuterOne() async throws {
        let archive = try makeVault(named: "Archive")
        let lab = try makeVault(named: "Archive/Lab", files: ["Results.md": "x"])
        let clock = ManualClock()
        let window = device.makeWorkspace(clock: clock)
        try await window.openFolderAsVault(lab)
        try await window.openFolderAsVault(archive)

        let opening = Task { await window.handle(lab.appendingPathComponent("Results.md")) }
        try await waitUntil("a window is asked for") { window.newWindowRequest != nil }
        try await waitUntil("the file is shown") {
            clock.advance(by: .seconds(11))
            return window.selection?.rawValue == "Lab/Results.md"
        }
        await opening.value
        XCTAssertNil(window.newWindowRequest, "The window is not opened late.")
    }

    func testAFileOfAVaultInsideAnotherBelongsToTheInnerOne() async throws {
        let archive = try makeVault(named: "Archive")
        let lab = try makeVault(named: "Archive/Lab", files: ["Results.md": "x"])
        let workspace = try await workspace(openOn: archive)
        try await workspace.openFolderAsVault(lab)
        try await workspace.openFolderAsVault(try makeVault(named: "Physics"))

        let location = lab.appendingPathComponent("Results.md").path
        await workspace.handle(try openingLink(toFileAt: location))

        XCTAssertEqual(workspace.title, "Lab")
        XCTAssertEqual(workspace.selection?.rawValue, "Results.md")
    }

    /// Obsidian's own example of `open?path=` leaves out `.md`, and `obsidian:///…` is short for it.
    func testAFullPathWithoutItsExtensionOpensTheNote() async throws {
        let vault = try makeVault(named: "Physics", files: ["Course/Lecture 1.md": "x", "Other.md": "x"])
        let workspace = try await workspace(openOn: vault)
        let noteLocation = vault.appendingPathComponent("Course/Lecture 1")
        await workspace.handle(try openingLink(toFileAt: noteLocation.path))
        XCTAssertEqual(workspace.selection?.rawValue, "Course/Lecture 1.md")

        await workspace.open(try VaultPath("Other.md"))
        await workspace.handle(try XCTUnwrap(URL(string: "obsidian://" + noteLocation.path(percentEncoded: true))))
        XCTAssertEqual(workspace.selection?.rawValue, "Course/Lecture 1.md")
        XCTAssertNil(workspace.errorMessage)
    }

    func testGraphiteLinksStillOpenNotes() async throws {
        let vault = try makeVault(named: "Physics", files: ["Note.md": "x"])
        let workspace = try await workspace(openOn: vault)
        await workspace.handle(try XCTUnwrap(URL(string: "graphite://open?vault=Physics&file=Note")))
        XCTAssertEqual(workspace.selection?.rawValue, "Note.md")
    }

    // MARK: ZIP archives

    func testAZippedFolderOfNotebooksAndFilesKeepsItsFoldersAndConvertsItsNotebooks() async throws {
        let vault = try makeVault(named: "Physics")
        let workspace = try await workspace(openOn: vault)
        let opened = try archive("Course.zip", [
            ("Course/", Data()),
            ("Course/Week 1/Synthetic lecture.goodnotes", try notebookBytes()),
            ("Course/Week 1/Slides.pdf", Data("%PDF-1.4 stand-in".utf8)),
            ("Course/Week 2/Synthetic note.note", try notebookBytes("Synthetic note.note")),
            ("Course/Readme.txt", Data("Read me".utf8)),
            ("__MACOSX/Course/._Readme.txt", Data("fork".utf8)),
        ])

        await workspace.handle(opened)
        let summary = try await waitForNotebookImport(in: workspace)

        XCTAssertEqual(Set(summary.outcomes.compactMap(\.importedNotebook?.pdf.rawValue)), ["Course/Week 1/Synthetic lecture.pdf", "Course/Week 2/Synthetic note.pdf"])
        XCTAssertEqual(summary.otherFileCount, 0, "The archive's other files are copied, not left behind.")
        XCTAssertTrue(exists("Course/Week 1/Slides.pdf", in: vault))
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Course/Readme.md"), encoding: .utf8), "Read me")
        XCTAssertFalse(exists("__MACOSX", in: vault))
        XCTAssertFalse(exists("Course 1", in: vault), "The notebooks go into the folder the files went into.")
        XCTAssertNil(workspace.errorMessage)
    }

    func testAnArchiveOfLooseFilesGoesIntoAFolderNamedAfterItBesideAFolderOfThatName() async throws {
        let vault = try makeVault(named: "Physics")
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Export"), withIntermediateDirectories: true)
        let workspace = try await workspace(openOn: vault)
        let opened = try archive("Export.zip", [("A.md", Data("a".utf8)), ("B.txt", Data("b".utf8))])

        await workspace.handle(opened)

        XCTAssertTrue(exists("Export 1/A.md", in: vault))
        XCTAssertTrue(exists("Export 1/B.md", in: vault))
        XCTAssertNil(workspace.notebookImport, "No notebook, no notebook import.")
    }

    func testAnArchiveOfOneFileImportsThatFileWhereTheArchiveWasOpened() async throws {
        let vault = try makeVault(named: "Physics")
        let workspace = try await workspace(openOn: vault)
        let opened = try archive("Shared.zip", [("Synthetic lecture.goodnotes", try notebookBytes())])

        await workspace.handle(opened)
        let summary = try await waitForNotebookImport(in: workspace)

        XCTAssertEqual(summary.outcomes.compactMap(\.importedNotebook?.pdf.rawValue), ["Synthetic lecture.pdf"])
        XCTAssertFalse(exists("Shared", in: vault))
    }

    func testWithNotebookImportOffANotebookInAnArchiveIsCopiedAsTheFileItIs() async throws {
        let vault = try makeVault(named: "Physics")
        let workspace = try await workspace(openOn: vault)
        workspace.preferences.setEnabled(.notebookImport, false)
        let opened = try archive("Course.zip", [("Course/Synthetic lecture.goodnotes", try notebookBytes()), ("Course/Notes.md", Data("n".utf8))])

        await workspace.handle(opened)

        XCTAssertNil(workspace.notebookImport)
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Course/Synthetic lecture.goodnotes")), try notebookBytes())
        XCTAssertTrue(exists("Course/Notes.md", in: vault))
    }

    func testAnArchiveThatCannotBeReadSaysSoAndLeavesNothing() async throws {
        let vault = try makeVault(named: "Physics")
        let workspace = try await workspace(openOn: vault)

        await workspace.handle(try outsideFile("Broken.zip", contents: "not an archive"))

        XCTAssertEqual(workspace.errorMessage, "Graphite could not import “Broken.zip”: it is not a ZIP archive, or its end is missing.")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in !name.hasPrefix(".") }, [])
    }

    func testEntriesLeftOutOfAnArchiveAreNamedAndTheRestIsImported() async throws {
        let vault = try makeVault(named: "Physics")
        let workspace = try await workspace(openOn: vault)
        let opened = try archive("Mixed.zip", [("../../Escape.md", Data("x".utf8)), ("Notes/Kept.md", Data("kept".utf8)),
                                               ("Notes/Other.md", Data("other".utf8))])

        await workspace.handle(opened)

        XCTAssertTrue(exists("Notes/Kept.md", in: vault))
        XCTAssertFalse(exists("Escape.md", in: vault))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vaultsFolder.deletingLastPathComponent().appendingPathComponent("Escape.md").path))
        XCTAssertEqual(workspace.errorMessage, "Some files of “Mixed.zip” were not imported: “../../Escape.md” (its name leads outside the archive).")
    }

    // MARK: No vault open

    func testWithNoVaultOpenTheOnlyKnownVaultOpensAndTakesTheFile() async throws {
        let vault = try makeVault(named: "Physics")
        _ = try await workspace(openOn: vault)
        let later = device.makeWorkspace()
        XCTAssertNil(later.store)

        await later.handle(try outsideFile("Waves.md", contents: "# Waves"))

        XCTAssertEqual(later.folderAccess?.root.resolvingSymlinksInPath(), vault.resolvingSymlinksInPath())
        XCTAssertTrue(exists("Waves.md", in: vault))
    }

    func testWithNoVaultOpenAndSeveralKnownTheFileWaitsForTheChosenVault() async throws {
        let physics = try makeVault(named: "Physics")
        let chemistry = try makeVault(named: "Chemistry")
        let first = try await workspace(openOn: physics)
        try await first.openFolderAsVault(chemistry)
        let later = device.makeWorkspace()

        await later.handle(try outsideFile("Waves.md", contents: "# Waves"))
        let waiting = try XCTUnwrap(later.openedFilesAwaitingVault)
        XCTAssertEqual(waiting.description, "“Waves.md”")
        XCTAssertNil(later.store, "Nothing opens before the person answers.")

        let chosen = try XCTUnwrap(later.vaultLibrary.vaults.first { vault in vault.name == "Physics" })
        await later.importOpenedFiles(waiting, into: chosen)

        XCTAssertNil(later.openedFilesAwaitingVault)
        XCTAssertTrue(exists("Waves.md", in: physics))
        XCTAssertFalse(exists("Waves.md", in: chemistry))
    }

    func testAFileOpenedWhileTheQuestionIsShownJoinsItAndTheQuestionIsAnsweredOnce() async throws {
        let physics = try makeVault(named: "Physics")
        let chemistry = try makeVault(named: "Chemistry")
        let first = try await workspace(openOn: physics)
        try await first.openFolderAsVault(chemistry)
        let later = device.makeWorkspace()

        await later.handle(try outsideFile("Waves.md", contents: "# Waves"))
        let shownQuestion = try XCTUnwrap(later.openedFilesAwaitingVault)
        await later.handle(try outsideFile("Optics.md", contents: "# Optics"))
        XCTAssertTrue(later.openedFilesAwaitingVault === shownQuestion)
        XCTAssertEqual(shownQuestion.description, "2 files")

        let chosen = try XCTUnwrap(later.vaultLibrary.vaults.first { vault in vault.name == "Chemistry" })
        await later.importOpenedFiles(shownQuestion, into: chosen)
        // The dialog's Cancel after its button, as a dismissal can send: already answered, so nothing is removed.
        await later.importOpenedFiles(shownQuestion, into: nil)

        XCTAssertTrue(exists("Waves.md", in: chemistry))
        XCTAssertTrue(exists("Optics.md", in: chemistry))
    }

    func testCancellingTheVaultChoiceRemovesTheCopyAndImportsNothing() async throws {
        let physics = try makeVault(named: "Physics")
        let chemistry = try makeVault(named: "Chemistry")
        let first = try await workspace(openOn: physics)
        try await first.openFolderAsVault(chemistry)
        let later = device.makeWorkspace()

        await later.handle(try outsideFile("Waves.md", contents: "# Waves"))
        let waiting = try XCTUnwrap(later.openedFilesAwaitingVault)
        let stagedCopy = try XCTUnwrap(waiting.files.files.first?.location)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedCopy.path), "The file is copied at once, before any vault opens.")
        await later.importOpenedFiles(waiting, into: nil)

        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedCopy.path))
        XCTAssertNil(later.store)
        XCTAssertFalse(exists("Waves.md", in: physics))
    }

    func testWithNoVaultKnownTheFileIsNotImportedAndThePersonIsTold() async throws {
        let workspace = device.makeWorkspace()
        await workspace.handle(try outsideFile("Waves.md", contents: "# Waves"))
        XCTAssertEqual(workspace.errorMessage, "Open or create a vault, then open “Waves.md” in Graphite again.")
    }

    // MARK: Wording

    func testTheWordingOfFailuresAndLeftOutEntries() {
        XCTAssertEqual(ArchiveImportWording.failure(.needsZip64, archiveName: "Big.zip"),
                       "Graphite could not import “Big.zip”: it is larger than 4 GB or holds more than 65,535 files, which Graphite does not unpack.")
        let entries = (1...7).map { number in UnpackedArchive.LeftOutEntry(name: "\(number).md", reason: .encrypted) }
        XCTAssertEqual(ArchiveImportWording.leftOut(entries, notCopied: [], archiveName: "Locked.zip"),
                       "Some files of “Locked.zip” were not imported: “1.md” (it is encrypted), “2.md” (it is encrypted), “3.md” (it is encrypted), "
                       + "“4.md” (it is encrypted), “5.md” (it is encrypted) and 2 more.")
        XCTAssertNil(ArchiveImportWording.leftOut([], notCopied: [], archiveName: "Fine.zip"))
    }
}
