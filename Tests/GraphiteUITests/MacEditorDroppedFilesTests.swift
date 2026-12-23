/**
 * File: MacEditorDroppedFilesTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Several files dropped at one point of a note in the Mac editor, each saved as an attachment by the
 *              workspace: every embed is whole, on a line of its own, in the order the files were dropped.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import XCTest
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// Three files dragged from the Finder onto the end of a note in the Mac app came out as
/// `![[Made-up handout 1.pdf]]`, `!![[Made-up picture 1.png]]` and `[[Made-up schedule 1.csv]]`
/// (2026-11-19): one embed took the next one's `!`, and the saves, each in a task of its own,
/// embedded the files in the order they happened to end.
@MainActor
final class MacEditorDroppedFilesTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var fixture: MacMarkdownEditorFixture?

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
    }

    override func tearDown() async throws {
        fixture?.tearDown()
        fixture = nil
    }

    private func editorOfANote(text: String) async throws -> (WorkspaceModel, MacMarkdownEditorFixture) {
        let vault = try TemporaryVault.make(prefix: "DroppedFilesVault", for: self).root.resolvingSymlinksInPath()
        try Data(text.utf8).write(to: vault.appendingPathComponent("Note.md"))
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        await workspace.open(try VaultPath("Note.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        let fixture = try MacMarkdownEditorFixture(showing: session)
        self.fixture = fixture
        session.isEditorAttached = true
        // As the pane connects the editor.
        fixture.coordinator.actions.insertAttachment = { [workspace, session] data, stem, fileExtension, range in
            workspace.saveAttachmentInOrder(data, stem: stem, fileExtension: fileExtension, into: session, at: range)
        }
        fixture.coordinator.actions.insertLinkToVaultFile = { [workspace, session] path, range in
            workspace.insertLinkInOrder(to: path, into: session, at: range)
        }
        return (workspace, fixture)
    }

    /// Applies each embed as the editor's view update does once a save has inserted it.
    private func applyInsertions(count: Int, in fixture: MacMarkdownEditorFixture) async throws {
        for _ in 0..<count {
            try await waitUntil { fixture.session.pendingInsertion != nil }
            fixture.coordinator.apply(try XCTUnwrap(fixture.session.pendingInsertion), to: fixture.textView)
        }
    }

    func testFilesDroppedAtTheEndOfANoteAreWholeEmbedsInTheirOrder() async throws {
        let text = "# Note\n\nSome text.\n![[Earlier.png]]\n"
        let (_, fixture) = try await editorOfANote(text: text)
        let dropPoint = NSRange(location: (text as NSString).length, length: 0)
        // As `insertAttachments` hands each file of one drop the same place.
        for (stem, fileExtension) in [("Handout", "pdf"), ("Picture", "png"), ("Schedule", "csv")] {
            fixture.textView.insertAttachment?(Data("\(stem)".utf8), stem, fileExtension, dropPoint)
        }
        try await applyInsertions(count: 3, in: fixture)
        let lines = fixture.textView.string.components(separatedBy: "\n").filter { line in line.contains("[[") }
        XCTAssertEqual(lines, ["![[Earlier.png]]", "![[Handout.pdf]]", "![[Picture.png]]", "![[Schedule.csv]]"], fixture.textView.string)
    }

    /// A drop on the note's title or above it asks for the note's start; the embeds go below the properties.
    func testFilesDroppedOnTheTitleOfANoteWithPropertiesGoBelowThemInTheirOrder() async throws {
        let properties = "---\ntags: made-up\n---\n"
        let (_, fixture) = try await editorOfANote(text: properties + "Some text.\n")
        for (stem, fileExtension) in [("Handout", "pdf"), ("Picture", "png"), ("Schedule", "csv")] {
            fixture.textView.insertAttachment?(Data("\(stem)".utf8), stem, fileExtension, NSRange(location: 0, length: 0))
        }
        try await applyInsertions(count: 3, in: fixture)
        XCTAssertEqual(fixture.textView.string, properties + "![[Handout.pdf]]\n![[Picture.png]]\n![[Schedule.csv]]\nSome text.\n")
    }

    /// A drawn table's or diagram's source is hidden under it, its last line holding the room it takes: a drop on it went
    /// in front of that line, splitting the table, or the diagram's closing fence from its line.
    func testADropOnADrawnBlockGoesBelowIt() async throws {
        for block in ["| a | b |\n| --- | --- |\n| 1 | 2 |", "```mermaid\ngraph TD\nA --> B\n```"] {
            let (_, fixture) = try await editorOfANote(text: "# Note\n\n\(block)\n\nAfter.\n")
            let textView = fixture.textView
            textView.keyCommandOwner = fixture.coordinator
            fixture.coordinator.environment = LivePreviewEnvironment(root: try XCTUnwrap(fixture.session.vaultRoot), textSize: 17, colorsEnabled: true, paletteHexByName: [:],
                                                                     drawingVersion: 0, resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
            fixture.coordinator.restyleEverything(in: textView, forcesBlockScan: true)
            fixture.scrollView.layoutSubtreeIfNeeded()
            let lastLine = (textView.string as NSString).range(of: try XCTUnwrap(block.components(separatedBy: "\n").last), options: .backwards)
            let lineRect = fixture.window.convertFromScreen(textView.firstRect(forCharacterRange: NSRange(location: lastLine.location, length: 1), actualRange: nil))
            let pointOnBlock = CGPoint(x: 200, y: lineRect.minY - 12)
            XCTAssertEqual(textView.characterIndexForInsertion(at: textView.convert(pointOnBlock, from: nil)), lastLine.location, "The point is on the drawn block.")
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("DroppedText-\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            pasteboard.clearContents()
            pasteboard.setString("Dropped text", forType: .string)

            XCTAssertTrue(textView.performDragOperation(PasteboardDraggingInfo(pasteboard: pasteboard, window: fixture.window, location: pointOnBlock)))

            XCTAssertEqual(textView.string, "# Note\n\n\(block)\n\nDropped text\n\nAfter.\n")
            textView.undoManager?.undo()
            XCTAssertEqual(textView.string, "# Note\n\n\(block)\n\nAfter.\n")

            // The note's own text moves there. A text view offers it as `.copy` and `.generic`, not as `.move`, and it was copied.
            fixture.coordinator.restyleEverything(in: textView, forcesBlockScan: true)
            fixture.scrollView.layoutSubtreeIfNeeded()
            textView.setSelectedRange(NSRange(location: 2, length: 4))
            pasteboard.clearContents()
            pasteboard.setString("Note", forType: .string)
            XCTAssertTrue(textView.performDragOperation(PasteboardDraggingInfo(pasteboard: pasteboard, window: fixture.window, location: pointOnBlock,
                                                                               sourceOperationMask: [.copy, .generic], source: textView)))
            XCTAssertEqual(textView.string, "# \n\n\(block)\n\nNote\n\nAfter.\n")
            fixture.tearDown()
            self.fixture = nil
        }
    }

    /// A picture dropped on an embedded PDF went into the note above it, and neither was drawn until the note was scrolled:
    /// showing the cursor, AppKit left the viewport empty (HUNT-450).
    func testAPictureDroppedOnADrawnPDFLeavesBothDrawn() async throws {
        let (_, fixture) = try await editorOfANote(text: "A line of text.\n\n![[Paper.pdf]]\n\nAnother line of text.\n")
        let textView = fixture.textView
        fixture.coordinator.environment = LivePreviewEnvironment(root: try XCTUnwrap(fixture.session.vaultRoot), textSize: 17, colorsEnabled: true, paletteHexByName: [:],
                                                                 drawingVersion: 0, resolve: { _, _ in nil }, open: { _ in }, follow: { _, _ in }, updateProperties: nil)
        fixture.window.makeFirstResponder(nil)
        fixture.coordinator.restyleEverything(in: textView, forcesBlockScan: true)
        func drawnBlockCount() -> Int { textView.subviews.count { subview in subview is RenderedBlockHostingView } }
        try await waitUntil("the PDF is drawn") {
            fixture.window.contentView?.layoutSubtreeIfNeeded()
            return drawnBlockCount() == 1
        }
        let pdf = try XCTUnwrap(textView.subviews.first { subview in subview is RenderedBlockHostingView })
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("DroppedPicture-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setData(Data("Boat".utf8), forType: .png)
        let pointOnPDF = pdf.convert(CGPoint(x: pdf.bounds.midX, y: 20), to: nil)

        XCTAssertTrue(textView.performDragOperation(PasteboardDraggingInfo(pasteboard: pasteboard, window: fixture.window, location: pointOnPDF)))
        try await applyInsertions(count: 1, in: fixture)

        try await waitUntil("the picture and the PDF are drawn") {
            fixture.window.contentView?.layoutSubtreeIfNeeded()
            return drawnBlockCount() == 2
        }
        XCTAssertNotEqual(textView.textLayoutManager?.textViewportLayoutController.viewportRange?.isEmpty, true)
    }

    func testFilesDroppedInTheMiddleOfALineAreWholeEmbedsInTheirOrder() async throws {
        let text = "# Note\n\nBefore after.\n"
        let (_, fixture) = try await editorOfANote(text: text)
        let dropPoint = NSRange(location: (text as NSString).range(of: " after").location, length: 0)
        for (stem, fileExtension) in [("Handout", "pdf"), ("Picture", "png"), ("Schedule", "csv")] {
            fixture.textView.insertAttachment?(Data("\(stem)".utf8), stem, fileExtension, dropPoint)
        }
        try await applyInsertions(count: 3, in: fixture)
        let embeds = fixture.textView.string.components(separatedBy: "\n").filter { line in line.contains("[[") }
        XCTAssertEqual(embeds, ["![[Handout.pdf]]", "![[Picture.png]]", "![[Schedule.csv]]"], fixture.textView.string)
        XCTAssertTrue(fixture.textView.string.contains("Before"), fixture.textView.string)
        XCTAssertTrue(fixture.textView.string.contains("after."), fixture.textView.string)
    }

    /// Photos and Mail write a dragged file only once it is let go, which can take seconds: typing went on meanwhile,
    /// and the embed cut into the text at the drop's old place (HUNT-541).
    func testFilesAnAppWritesAfterTheDropGoWhereTheyWereDroppedPastWhatWasTypedMeanwhile() async throws {
        let text = "# Note\n\nFirst line.\nSecond line.\n"
        let (_, fixture) = try await editorOfANote(text: text)
        let sources = try TemporaryVault.make(prefix: "PromisedFiles", files: ["Handout.pdf": "pdf", "Picture.png": "png"], for: self).root
        let files = ["Handout.pdf", "Picture.png"].map { name in DroppedFile(location: sources.appendingPathComponent(name), stagingFolder: nil) }
        let dropPoint = NSRange(location: (text as NSString).length, length: 0)
        let (writtenFiles, promise) = AsyncStream.makeStream(of: [DroppedFile].self)

        fixture.textView.insertReceivedFiles(at: dropPoint) {
            for await files in writtenFiles { return files }
            return []
        }
        fixture.textView.insertText("Typed while the photo came. ", replacementRange: (text as NSString).range(of: "First"))
        promise.yield(files)
        promise.finish()
        try await applyInsertions(count: 2, in: fixture)

        XCTAssertEqual(fixture.textView.string.trimmingCharacters(in: .newlines),
                       "# Note\n\nTyped while the photo came.  line.\nSecond line.\n![[Handout.pdf]]\n![[Picture.png]]")
    }

    /// The note was switched to the reading view while the files came: with no editor to follow their places, each went
    /// in before the one before it.
    func testFilesThatArriveAfterTheEditorIsGoneAreInTheirOrder() async throws {
        let (workspace, fixture) = try await editorOfANote(text: "# Note\n")
        let sources = try TemporaryVault.make(prefix: "PromisedFiles", files: ["Handout.pdf": "pdf", "Picture.png": "png", "Schedule.csv": "csv"], for: self).root
        let files = ["Handout.pdf", "Picture.png", "Schedule.csv"].map { name in DroppedFile(location: sources.appendingPathComponent(name), stagingFolder: nil) }
        let (writtenFiles, promise) = AsyncStream.makeStream(of: [DroppedFile].self)
        fixture.textView.insertReceivedFiles(at: NSRange(location: 7, length: 0)) {
            for await files in writtenFiles { return files }
            return []
        }

        fixture.coordinator.discardRetainedEditor()
        fixture.session.isEditorAttached = false
        promise.yield(files)
        promise.finish()

        try await waitUntil("the files are in the note") { fixture.session.text.components(separatedBy: "[[").count == 4 }
        let embeds = fixture.session.text.components(separatedBy: "\n").filter { line in line.contains("[[") }
        XCTAssertEqual(embeds, ["![[Handout.pdf]]", "![[Picture.png]]", "![[Schedule.csv]]"], workspace.errorMessage ?? fixture.session.text)
    }

    /// A photo can take longer to come than its note stays open: it was lost without a word.
    func testAFileThatArrivesAfterItsNoteWasClosedIsSavedInTheVaultAndThePersonIsTold() async throws {
        let (workspace, fixture) = try await editorOfANote(text: "# Note\n")
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        let sources = try TemporaryVault.make(prefix: "PromisedFiles", files: ["Handout.pdf": "pdf"], for: self).root
        let (writtenFiles, promise) = AsyncStream.makeStream(of: [DroppedFile].self)
        fixture.textView.insertReceivedFiles(at: NSRange(location: 0, length: 0)) {
            for await files in writtenFiles { return files }
            return []
        }

        fixture.coordinator.discardRetainedEditor()
        await workspace.closeTab(try XCTUnwrap(workspace.layout.tabID(showing: try VaultPath("Note.md"))))
        promise.yield([DroppedFile(location: sources.appendingPathComponent("Handout.pdf"), stagingFolder: nil)])
        promise.finish()

        try await waitUntil("the person is told") { workspace.errorMessage?.contains("its note is no longer open") == true }
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Handout.pdf")), Data("pdf".utf8))
    }

    /// The vault opened meanwhile has a note of the same name, which is another note.
    func testAFileThatArrivesAfterAnotherVaultWasOpenedGoesToTheVaultOfItsNote() async throws {
        let (workspace, fixture) = try await editorOfANote(text: "# Note\n")
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        let otherVault = try TemporaryVault.make(prefix: "OtherVault", files: ["Note.md": "Other"], for: self).root.resolvingSymlinksInPath()
        let sources = try TemporaryVault.make(prefix: "PromisedFiles", files: ["Handout.pdf": "pdf"], for: self).root
        let (writtenFiles, promise) = AsyncStream.makeStream(of: [DroppedFile].self)
        fixture.textView.insertReceivedFiles(at: NSRange(location: 0, length: 0)) {
            for await files in writtenFiles { return files }
            return []
        }

        fixture.coordinator.discardRetainedEditor()
        try await workspace.openFolderAsVault(otherVault)
        await workspace.open(try VaultPath("Note.md"))
        promise.yield([DroppedFile(location: sources.appendingPathComponent("Handout.pdf"), stagingFolder: nil)])
        promise.finish()

        try await waitUntil("the person is told") { workspace.errorMessage?.contains("its note is no longer open") == true }
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Handout.pdf")), Data("pdf".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherVault.appendingPathComponent("Handout.pdf").path))
        XCTAssertEqual(workspace.markdownSession?.text, "Other")
    }

    /// HUNT-673: Quitting right after a picture was pasted ended Graphite before the note had its embed.
    func testSavingWhatIsOpenWaitsForAPastedFileAndItsEmbed() async throws {
        let (workspace, fixture) = try await editorOfANote(text: "# Note\n")
        let note = fixture.coordinator.session
        // Without an editor, an embed goes into the note's text as soon as its file is saved.
        note.isEditorAttached = false
        workspace.saveAttachmentInOrder(Data("picture".utf8), stem: "Pasted", fileExtension: "png", into: note, at: NSRange(location: 7, length: 0))

        try await workspace.openWindow.saveOpenDocuments()

        XCTAssertEqual(try Data(contentsOf: note.vaultRoot.appendingPathComponent("Pasted.png")), Data("picture".utf8))
        let savedText = try String(contentsOf: note.vaultRoot.appendingPathComponent("Note.md"), encoding: .utf8)
        XCTAssertTrue(savedText.contains("![[Pasted.png]]"), savedText)
    }

    /// The same for a file dropped on a note in the reading view, which is read before it is asked for (HUNT-670).
    func testAFileImportedAfterAnotherVaultWasOpenedGoesToTheVaultOfItsNote() async throws {
        let (workspace, fixture) = try await editorOfANote(text: "# Note\n")
        let note = fixture.coordinator.session
        let otherVault = try TemporaryVault.make(prefix: "OtherVault", files: ["Note.md": "Other"], for: self).root.resolvingSymlinksInPath()
        let sources = try TemporaryVault.make(prefix: "DroppedFiles", files: ["Handout.pdf": "pdf"], for: self).root
        fixture.coordinator.discardRetainedEditor()
        try await workspace.openFolderAsVault(otherVault)
        await workspace.open(try VaultPath("Note.md"))

        await workspace.importAttachment(from: sources.appendingPathComponent("Handout.pdf"), into: note)

        XCTAssertEqual(try Data(contentsOf: note.vaultRoot.appendingPathComponent("Handout.pdf")), Data("pdf".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherVault.appendingPathComponent("Handout.pdf").path))
        XCTAssertEqual(workspace.markdownSession?.text, "Other")
    }

    /// A file from the Finder can be in iCloud alone, or on a slow disk: reading it as it was pasted stopped the window
    /// until it had come (HUNT-586).
    func testFilesPastedFromTheFinderAreReadAfterThePasteHasReturned() async throws {
        let (_, fixture) = try await editorOfANote(text: "# Note\n")
        let sources = try TemporaryVault.make(prefix: "FinderFiles", files: ["Handout.pdf": "pdf", "Picture.png": "png"], for: self).root
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("DroppedFiles-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects(["Handout.pdf", "Picture.png"].map { name in sources.appendingPathComponent(name) as NSURL })
        var savedFiles: [String] = []
        fixture.textView.insertAttachment = { _, stem, fileExtension, _ in savedFiles.append(stem + "." + fileExtension) }
        fixture.textView.pastingPasteboard = pasteboard

        fixture.textView.paste(nil)

        XCTAssertEqual(savedFiles, [], "Nothing is read while the paste holds the main thread.")
        try await waitUntil("both files are saved") { savedFiles.count == 2 }
        XCTAssertEqual(savedFiles, ["Handout.pdf", "Picture.png"])
    }

    /// A file dragged from the Finder's window on the vault's own folder was copied beside itself, and the note got the copy.
    func testAFileOfTheVaultPastedFromTheFinderIsLinkedNotCopied() async throws {
        let text = "# Note\n\nSome text.\n"
        let (workspace, fixture) = try await editorOfANote(text: text)
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        for name in ["Picture.png", "Other.md"] { try Data(name.utf8).write(to: vault.appendingPathComponent(name)) }
        let outside = try TemporaryVault.make(prefix: "FinderFiles", files: ["Handout.pdf": "pdf"], for: self).root
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("DroppedFiles-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects([vault.appendingPathComponent("Picture.png") as NSURL, outside.appendingPathComponent("Handout.pdf") as NSURL,
                                 vault.appendingPathComponent("Other.md") as NSURL])
        fixture.textView.pastingPasteboard = pasteboard
        fixture.textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))

        fixture.textView.paste(nil)
        try await applyInsertions(count: 3, in: fixture)

        XCTAssertEqual(fixture.textView.string, text + "![[Picture.png]]\n![[Handout.pdf]]\n[[Other]]\n")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).sorted(), ["Handout.pdf", "Note.md", "Other.md", "Picture.png"])
    }

    /// The same for Insert › Files, whose picker can show the vault's folder too.
    func testAFileOfTheVaultChosenInTheFilePickerIsLinkedNotCopied() async throws {
        let (workspace, fixture) = try await editorOfANote(text: "# Note\n")
        let vault = try XCTUnwrap(workspace.folderAccess?.root)
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Pictures"), withIntermediateDirectories: true)
        try Data("png".utf8).write(to: vault.appendingPathComponent("Pictures/Photo.png"))
        fixture.session.isEditorAttached = false

        let isInserted = await workspace.importAttachment(from: vault.appendingPathComponent("Pictures/Photo.png"), into: fixture.session)

        XCTAssertTrue(isInserted)
        XCTAssertTrue(fixture.session.text.contains("Photo.png]]"), fixture.session.text)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Photo.png").path))
    }

    /// A photo its app could not write, such as one it failed to download, left the note as it was without a word.
    func testAPromiseThatBringsNoFileIsReported() async throws {
        let (_, fixture) = try await editorOfANote(text: "# Note\n")
        fixture.textView.insertReceivedFiles(at: NSRange(location: 0, length: 0)) { [] }
        try await waitUntil("the person is told") { fixture.session.errorMessage == NativeMarkdownEditor.unreadableItemMessage }
        XCTAssertEqual(fixture.textView.string, "# Note\n")
    }

    /// One promise of several files writes them into one folder: a ZIP or a notebook among them, dealt with first, took
    /// the folder with it, and the others could not be imported (HUNT-542).
    func testFilesOfOnePromiseAreStagedApart() throws {
        let folder = try DroppedFileStaging.makeStagingFolder()
        let locations = ["Slides.zip", "Handout.pdf"].map { name in folder.appendingPathComponent(name) }
        for location in locations { try Data(location.lastPathComponent.utf8).write(to: location) }

        let files = MacDroppedFiles.separatelyStaged(locations, in: folder)
        let batches = DroppedFileBatch(files: files).split(at: files.prefix(1).map(\.location))
        batches.atLocations.discard()

        XCTAssertEqual(files.map(\.location.lastPathComponent), ["Slides.zip", "Handout.pdf"])
        XCTAssertEqual(try Data(contentsOf: files[1].location), Data("Handout.pdf".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        batches.others.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[1].location.path), "Nothing of the drop is kept.")
    }

    /// On a busy Mac every save can end before the editor shows the first embed: the later
    /// embeds are then placed in a text that already holds the ones still waiting.
    func testFilesWhoseSavesAllEndBeforeTheEditorShowsTheFirstAreInTheirOrder() async throws {
        for text in ["# Note\n\nSome text.\n", "# Note\n\nBefore after.\n"] {
            let (_, fixture) = try await editorOfANote(text: text)
            let dropPoint = NSRange(location: text.hasSuffix("after.\n") ? (text as NSString).range(of: " after").location : (text as NSString).length, length: 0)
            for (stem, fileExtension) in [("Handout", "pdf"), ("Picture", "png"), ("Schedule", "csv")] {
                fixture.textView.insertAttachment?(Data("\(stem)".utf8), stem, fileExtension, dropPoint)
            }
            await fixture.session.lastAttachmentSave?.value
            try await applyInsertions(count: 3, in: fixture)
            let embeds = fixture.textView.string.components(separatedBy: "\n").filter { line in line.contains("[[") }
            XCTAssertEqual(embeds, ["![[Handout.pdf]]", "![[Picture.png]]", "![[Schedule.csv]]"], fixture.textView.string)
            fixture.tearDown()
            self.fixture = nil
        }
    }
}
#endif
