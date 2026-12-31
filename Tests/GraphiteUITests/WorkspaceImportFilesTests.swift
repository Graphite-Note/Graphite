/**
 * File: WorkspaceImportFilesTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Import and drops from other apps: copies into a folder, never moves the source.
 *
 * Authors: Bahey Shalash
 * Version: 0.9
 * Date: 31/12/2026
 */

import XCTest
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteIndex
import GraphiteApple
import GraphiteFixtures
@testable import GraphiteUI
import GraphiteTestSupport

/// Import and drops from other apps: copies into a folder, never moves the source.
@MainActor
final class WorkspaceImportFilesTests: XCTestCase {
    private func makeWorkspace(files: [String: String]) async throws -> (WorkspaceModel, URL) {
        let vault = try TemporaryVault.make(prefix: "ImportFiles", files: files, for: self).root
        let indexFolder = try TemporaryVault.make(prefix: "ImportFilesIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        return (workspace, vault)
    }

    private func outsideFile(named name: String, contents: String) throws -> URL {
        let folder = try TemporaryVault.make(prefix: "ImportSources", for: self).root
        let location = folder.appendingPathComponent(name)
        try Data(contents.utf8).write(to: location)
        return location
    }

    func testAPdfAndAnImageAreCopiedIntoTheFolderAndTheSourcesStay() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Course/Existing.md": "x"])
        let pdf = try outsideFile(named: "Slides.pdf", contents: "pdf")
        let image = try outsideFile(named: "Board.png", contents: "png")
        await workspace.importFiles(from: [pdf, image], into: try VaultPath("Course"))
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Slides.pdf").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course/Board.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdf.path), "The source is copied, never moved.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
    }

    func testAFileThatFailsInTheMiddleOfAnImportLeavesTheOthersInTheVault() async throws {
        let (workspace, vault) = try await makeWorkspace(files: [:])
        let copies = try ["First", "Gone", "Last"].map { name in try DroppedFileStaging.stage(outsideFile(named: name + ".pdf", contents: name)) }
        try FileManager.default.removeItem(at: copies[1].copy)
        let staged = DroppedFileBatch(files: copies.map { copy in DroppedFile(location: copy.copy, stagingFolder: copy.folder) })
        let importedPaths = await workspace.importFiles(from: staged.locations, into: try VaultPath("Course"), stagedCopies: staged)
        XCTAssertEqual(importedPaths.map(\.rawValue), ["Course/First.pdf", "Course/Last.pdf"])
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Course/First.pdf"), encoding: .utf8), "First")
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Course/Last.pdf"), encoding: .utf8), "Last")
        XCTAssertTrue(workspace.errorMessage?.hasPrefix("Could not import “Gone.pdf”.") == true, workspace.errorMessage ?? "Nothing was said.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: copies[2].folder.path), "The temporary copies go once the files are in the vault.")
    }

    func testATextFileBecomesANoteUnderAFreeName() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Notes.md": "existing"])
        await workspace.importFiles(from: [try outsideFile(named: "Notes.txt", contents: "from text")], into: .root)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Notes.md"), encoding: .utf8), "existing")
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Notes 1.md"), encoding: .utf8), "from text")
    }

    /// With the notebook import on, as it is at first, a folder of notes went to it whole: nothing was copied, and a report
    /// said that the folder has no notebooks (HUNT-544).
    func testAFolderWithoutNotebooksIsCopiedWhole() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Courses/Existing.md": "x"])
        XCTAssertNotNil(workspace.notebookFileImporter, "The notebook import is on.")
        let sources = try TemporaryVault.make(prefix: "ImportedFolderSources", files: ["Biology/Cells.md": "membrane", "Biology/Figures/Cell.png": "png"],
                                              for: self).root
        let folder = sources.appendingPathComponent("Biology", isDirectory: true)

        let importedPaths = await workspace.importFiles(from: [folder], into: try VaultPath("Courses"))

        XCTAssertEqual(importedPaths, [try VaultPath("Courses/Biology")])
        XCTAssertNil(workspace.notebookImport, "No notebook import starts for it.")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try String(contentsOf: vault.appendingPathComponent("Courses/Biology/Cells.md"), encoding: .utf8), "membrane")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Courses/Biology/Figures/Cell.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path), "The source is copied, never moved.")
    }

    /// What follows a dot in a folder's name is no file extension: the second "Week 1.2" became "Week 1 1.2", and a folder
    /// "Drafts.txt" became "Drafts.md".
    func testAFolderWithADotInItsNameKeepsItsName() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["Week 1.2/Existing.md": "x"])
        let sources = try TemporaryVault.make(prefix: "ImportedFolderSources", files: ["Week 1.2/Entropy.md": "disorder", "Drafts.txt/Plan.md": "plan"],
                                              for: self).root
        let folders = ["Week 1.2", "Drafts.txt"].map { name in sources.appendingPathComponent(name, isDirectory: true) }

        let importedPaths = await workspace.importFiles(from: folders, into: .root)

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(importedPaths, [try VaultPath("Week 1.2 1"), try VaultPath("Drafts.txt")])
    }

    func testAFolderThatHoldsTheVaultIsNotCopiedIntoIt() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Existing.md": "x"])
        await workspace.importFiles(from: [vault], into: .root)
        XCTAssertEqual(workspace.errorMessage, "Could not import “\(vault.lastPathComponent)”.")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path), ["Existing.md"])
    }

    /// The folder was listed with its notes, but search, links and the quick switcher did not find them (HUNT-540).
    func testTheNotesOfAnImportedFolderAreFoundBySearch() async throws {
        var device = try IsolatedWorkspaceDevice.make(for: self)
        // No scan of the whole vault comes to the test's help.
        device.minimumSpacingOfSpacedScans = .seconds(3_600)
        let vault = try TemporaryVault.make(prefix: "ImportedFolderVault", files: ["Existing.md": "x"], for: self).root.resolvingSymlinksInPath()
        let sources = try TemporaryVault.make(prefix: "ImportedFolderSources", files: ["Thermodynamics/Week 1/Entropy.md": "disorder"], for: self).root
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed") { workspace.indexScan.hasFinished && !workspace.indexScan.isRunning }
        let index = try XCTUnwrap(workspace.index)

        let importedPaths = await workspace.importFiles(from: [sources.appendingPathComponent("Thermodynamics", isDirectory: true)], into: .root)

        XCTAssertNil(workspace.errorMessage)
        let folder = try VaultPath("Thermodynamics")
        XCTAssertEqual(importedPaths, [folder])
        try await waitUntil("the folder is indexed") { !workspace.indexScan.isRunning }
        let indexedPaths = try await index.paths(inside: folder)
        XCTAssertEqual(indexedPaths.map(\.rawValue), ["Thermodynamics/Week 1/Entropy.md"])
        workspace.sidebarSearch.query = "disorder"
        await workspace.search()
        XCTAssertEqual(workspace.sidebarSearch.results.map(\.path.rawValue), ["Thermodynamics/Week 1/Entropy.md"])
    }

    // MARK: Drops on a note in the reading view

    /// The reading view has no cursor: a file from another app is saved as an attachment and
    /// embedded at the end of the note, and an item of the vault is linked there, in the
    /// order dropped. The source file stays where it was.
    func testFilesDroppedOnANoteInTheReadingViewAreEmbeddedAtItsEnd() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Note.md": "First line\n", "Course/Slides.pdf": "pdf"])
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let photo = try outsideFile(named: "Board.png", contents: "png")
        let providers = [NSItemProvider(object: photo as NSURL), try vaultItemProvider(path: "Course/Slides.pdf")]

        XCTAssertTrue(workspace.receiveDrop(providers, intoNote: session))
        try await waitUntil("both items are in the note") { session.text.contains("Board.png") && session.text.contains("Slides.pdf") }

        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(session.text.hasPrefix("First line\n"), session.text)
        let photoEmbed = try XCTUnwrap(session.text.range(of: "![[Board.png]]"), session.text)
        let slidesLink = try XCTUnwrap(session.text.range(of: "Slides.pdf"), session.text)
        XCTAssertLessThan(photoEmbed.lowerBound, slidesLink.lowerBound, "In the order dropped.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Board.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: photo.path), "The source is copied, never moved.")
    }

    /// Three files dropped at once on the reading view are all saved and embedded, in the order dropped. (A Finder drop of
    /// a PDF, a picture and a CSV on the Mac app's reading view once added only the first two; that loss did not happen
    /// here, outside the app's sandbox.)
    func testThreeFilesDroppedAtOnceOnTheReadingViewAreAllEmbeddedInTheirOrder() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Note.md": "First line\n"])
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let files = [try outsideFile(named: "Handout.pdf", contents: "pdf"), try outsideFile(named: "Picture.png", contents: "png"),
                     try outsideFile(named: "Schedule.csv", contents: "day,room\nMonday,BC 01\n")]

        XCTAssertTrue(workspace.receiveDrop(files.map { file in NSItemProvider(object: file as NSURL) }, intoNote: session))
        try await waitUntil("the three files are in the note") { session.text.contains("Schedule.csv") }

        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(session.text, "First line\n![[Handout.pdf]]\n![[Picture.png]]\n![[Schedule.csv]]\n")
        for name in ["Handout.pdf", "Picture.png", "Schedule.csv"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent(name).path), name)
        }
    }

    /// SwiftUI hands over a file the Finder drags by its type alone; the drag's pasteboard tells which files they are. One
    /// that is in the vault was copied beside itself.
    func testAFileOfTheVaultDroppedOnTheReadingViewIsLinkedNotCopied() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Note.md": "First line\n", "Figures/Board.png": "png"])
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let files = [vault.appendingPathComponent("Figures/Board.png"), try outsideFile(named: "Schedule.csv", contents: "day,room\n")]
        let providers = files.map { file in
            let provider = NSItemProvider()
            let type = file.pathExtension == "png" ? UTType.png : UTType.commaSeparatedText
            provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all) { completion in
                completion(file, false, nil)
                return nil
            }
            return provider
        }

        XCTAssertTrue(workspace.receiveDrop(providers, intoNote: session, draggedFileAddresses: files))
        try await waitUntil("both files are in the note") { session.text.contains("Schedule.csv") }

        XCTAssertTrue(session.text.hasPrefix("First line\n![[Board.png]]\n"), session.text)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Board.png").path), "No second copy.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Schedule.csv").path), "A file from outside is copied in.")
    }

    func testADropOfAWebAddressOnANoteIsRefused() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["Note.md": "Text\n"])
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        XCTAssertFalse(workspace.receiveDrop([NSItemProvider(object: URL(string: "https://example.com")! as NSURL)], intoNote: session))
        XCTAssertEqual(session.text, "Text\n")
    }

    private func vaultItemProvider(path: String) throws -> NSItemProvider {
        let encoded = try JSONEncoder().encode(VaultItemTransfer(path: path))
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.graphiteVaultItem.identifier, visibility: .all) { completion in
            completion(encoded, nil)
            return nil
        }
        return provider
    }

    /// HUNT-594: tiles dropped together on a folder of the library offered an Undo each, and only the last could be taken back.
    func testVaultItemsDroppedTogetherMoveWithOneUndo() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Courses/Existing.md": "x", "Lecture.md": "a", "Notes.md": "b"])
        let providers = [try vaultItemProvider(path: "Lecture.md"), try vaultItemProvider(path: "Notes.md")]
        XCTAssertTrue(workspace.receiveDrop(providers, into: try VaultPath("Courses")))
        try await waitUntil("one Undo stands for both moves") { workspace.fileUndo.lastAction?.message == "Moved 2 items to Courses" }
        for name in ["Lecture.md", "Notes.md"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Courses/" + name).path), name)
        }
    }

    /// A photo its app could not write, such as one it failed to download, left the file list as it was without a word.
    func testADropWhoseFilesNeverCameSaysSo() async throws {
        let (workspace, _) = try await makeWorkspace(files: ["Courses/Existing.md": "x"])
        let importedPaths = await workspace.importFiles(from: [], into: try VaultPath("Courses"), stagedCopies: DroppedFileBatch(files: []))
        XCTAssertEqual(importedPaths, [])
        XCTAssertEqual(workspace.errorMessage, "The dropped files could not be read, so nothing was added.")
    }

    // MARK: Notebooks dragged in from another app
    private func waitForNotebookImportToEnd(_ workspace: WorkspaceModel) async throws -> NotebookImportSummary {
        try await waitUntil("the notebook import has ended", timeoutSeconds: 30) {
            if case .finished = workspace.notebookImport?.state { true } else { false }
        }
        guard case .finished(let summary)? = workspace.notebookImport?.state else { throw GraphiteError.unavailable("The import did not end.") }
        return summary
    }

    func testANotebookDroppedFromFilesIsConvertedBeforeItsTemporaryCopyIsRemoved() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Courses/Existing.md": "x"])
        let notebook = FixtureFolders.syntheticNotebooks.appendingPathComponent("Synthetic note.note")
        let provider = try XCTUnwrap(NSItemProvider(contentsOf: notebook))
        XCTAssertTrue(workspace.receiveDrop([provider], into: try VaultPath("Courses")))
        let summary = try await waitForNotebookImportToEnd(workspace)
        XCTAssertEqual(summary.importedCount, 1, "The conversion read the copy the drop made, so the copy was still there.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Courses/Synthetic note.pdf").path))
    }

    func testTheTemporaryCopiesStayUntilTheNotebookImportEndsAndGoThen() async throws {
        let (workspace, _) = try await makeWorkspace(files: [:])
        let notebook = FixtureFolders.syntheticNotebooks.appendingPathComponent("Synthetic note.note")
        let staged = try DroppedFileStaging.stage(notebook)
        let batch = DroppedFileBatch(files: [DroppedFile(location: staged.copy, stagingFolder: staged.folder)])
        await workspace.importFiles(from: batch.locations, into: .root, stagedCopies: batch)
        _ = try await waitForNotebookImportToEnd(workspace)
        try await waitUntil("the temporary copies are removed") { !FileManager.default.fileExists(atPath: staged.folder.path) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.folder.path), "Nothing of the drop is kept once the conversion has ended.")
    }

    func testTheTemporaryCopiesOfOrdinaryFilesGoAsSoonAsTheyAreCopiedIn() async throws {
        let (workspace, vault) = try await makeWorkspace(files: [:])
        let original = try outsideFile(named: "Slides.pdf", contents: "pdf")
        let staged = try DroppedFileStaging.stage(original)
        let batch = DroppedFileBatch(files: [DroppedFile(location: staged.copy, stagingFolder: staged.folder)])
        await workspace.importFiles(from: batch.locations, into: .root, stagedCopies: batch)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Slides.pdf").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.folder.path))
    }

    /// The notebook's conversion ended while the other file of the drop still waited its turn: its copy must still be there.
    func testANotebookThatEndsFirstLeavesTheOtherStagedCopiesOfTheDrop() async throws {
        let (workspace, _) = try await makeWorkspace(files: [:])
        let notebook = try DroppedFileStaging.stage(FixtureFolders.syntheticNotebooks.appendingPathComponent("Synthetic note.note"))
        let other = try DroppedFileStaging.stage(try outsideFile(named: "Later.waiting", contents: "later"))
        let batch = DroppedFileBatch(files: [DroppedFile(location: notebook.copy, stagingFolder: notebook.folder),
                                             DroppedFile(location: other.copy, stagingFolder: other.folder)])
        var otherCopyWasThereWhenItsTurnCame: Bool?
        let waitingImporter = FileTypeImporter(fileExtensions: ["waiting"]) { files, _ in
            do {
                _ = try await self.waitForNotebookImportToEnd(workspace)
                try await waitUntil("the notebook's copy is removed") { !FileManager.default.fileExists(atPath: notebook.folder.path) }
            } catch { XCTFail("\(error)") }
            otherCopyWasThereWhenItsTurnCame = files.allSatisfy { file in FileManager.default.fileExists(atPath: file.path) }
        }
        await workspace.importFiles(from: batch.locations, into: .root, stagedCopies: batch, importers: [waitingImporter])
        XCTAssertEqual(otherCopyWasThereWhenItsTurnCame, true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: other.folder.path), "It goes once it was dealt with.")
    }

    /// The files left when another vault was opened in the window went into that vault.
    func testFilesStillWaitingGoIntoTheVaultTheImportBeganIn() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Courses/Existing.md": "x"])
        let otherVault = try TemporaryVault.make(prefix: "ImportFilesOther", for: self).root
        let slowFile = try outsideFile(named: "Slow.waiting", contents: "slow")
        let waitingImporter = FileTypeImporter(fileExtensions: ["waiting"]) { _, _ in
            workspace.folderAccess = FolderAccess(root: otherVault)
            workspace.store = VaultStore(root: otherVault)
        }
        let importedPaths = await workspace.importFiles(from: [slowFile, try outsideFile(named: "Slides.pdf", contents: "pdf")],
                                                        into: try VaultPath("Courses"), importers: [waitingImporter])
        XCTAssertEqual(importedPaths, [], "A file opened from another app would be opened by its path in the vault now open.")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Courses/Slides.pdf").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherVault.appendingPathComponent("Courses").path))
    }

    /// While another import runs, none starts: its copies have no one else to remove them.
    func testTheCopiesOfANotebookNoImportTookAreRemoved() async throws {
        let (workspace, _) = try await makeWorkspace(files: [:])
        let source = FixtureFolders.syntheticNotebooks.appendingPathComponent("Synthetic note.note")
        let held = try DroppedFileStaging.stage(source)
        let holding = DroppedFileBatch(files: [DroppedFile(location: held.copy, stagingFolder: held.folder)])
        await workspace.importFiles(from: holding.locations, into: .root, stagedCopies: holding)
        let refused = try DroppedFileStaging.stage(source)
        let refusedBatch = DroppedFileBatch(files: [DroppedFile(location: refused.copy, stagingFolder: refused.folder)])
        await workspace.importFiles(from: refusedBatch.locations, into: .root, stagedCopies: refusedBatch)
        XCTAssertFalse(FileManager.default.fileExists(atPath: refused.folder.path))
        _ = try await waitForNotebookImportToEnd(workspace)
    }
}
