/**
 * File: AttachmentsDuringMovesTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A picture pasted into a note while its folder moves goes to the note's new place, and one added after a move
 *              does not take the name of the one the note shows; nor does a cover or a sticker.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 24/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// With attachments kept in a folder beside the note, a paste made while the note's folder moved made that folder again at
/// the old place, with the picture alone in it.
@MainActor
final class AttachmentsDuringMovesTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    func testAPicturePastedWhileTheNotesFolderMovesGoesToTheNewPlace() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "Course/Lecture.md": "Text\n", ".obsidian/app.json": #"{"attachmentFolderPath":"./Pictures"}"#
        ])
        try await testBed.open("Course/Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        let store = try XCTUnwrap(workspace.store)
        // The steps of a move (`completeMove`), with the paste between the folder's move and the note's.
        let heldSaves = workspace.holdSavesOfOpenNotes(inside: try VaultPath("Course"))
        try FileManager.default.moveItem(at: vault.appendingPathComponent("Course"), to: vault.appendingPathComponent("Archive"))
        let pasting = Task { @MainActor in await workspace.saveAttachment(Data("picture".utf8), stem: "Photo", fileExtension: "png", into: note) }
        for _ in 0..<50 { _ = try await store.settings() } // The paste has its turns meanwhile.
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course").path))
        try note.followFile(to: try VaultPath("Archive/Lecture.md"))
        workspace.followMoveInNavigation(from: try VaultPath("Course"), to: try VaultPath("Archive"))
        heldSaves.release()
        let isSaved = await pasting.value

        XCTAssertTrue(isSaved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Archive/Pictures/Photo.png").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course").path), "The old folder does not come back.")
        XCTAssertTrue(note.text.contains("Photo.png"), note.text)
    }

    /// Text typed during a move that rewrites a link in the note goes to a copy, and the tab loads the moved note again: the
    /// session the picture was pasted into stays at the old place.
    func testAPicturePastedIntoANoteTheMoveLeavesBehindGoesToTheNewPlaceToo() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "Course/Lecture.md": "Text\n", ".obsidian/app.json": #"{"attachmentFolderPath":"./Pictures"}"#
        ])
        try await testBed.open("Course/Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        let heldSaves = workspace.holdSavesOfOpenNotes(inside: try VaultPath("Course"))
        try FileManager.default.moveItem(at: vault.appendingPathComponent("Course"), to: vault.appendingPathComponent("Archive"))
        let pasting = Task { @MainActor in await workspace.saveAttachment(Data("picture".utf8), stem: "Photo", fileExtension: "png", into: note) }
        // The note's session does not follow its file, so its tab lets go of it.
        workspace.followMoveInNavigation(from: try VaultPath("Course"), to: try VaultPath("Archive"))
        heldSaves.release()
        let isSaved = await pasting.value

        XCTAssertTrue(isSaved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Archive/Pictures/Photo.png").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Course").path), "The old folder does not come back.")
        XCTAssertNotNil(workspace.errorMessage, "The person is told where the picture is and that the note does not show it.")
    }

    /// A note moved away from its picture went on showing it until another picture of that name was added beside the note.
    func testAnAddedPictureDoesNotTakeTheNameAnotherPictureIsShownBy() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "Course/Lecture.md": "![[Photo.png]]\n", "Course/Pictures/Photo.png": "first", "Archive/Other.md": "",
            ".obsidian/app.json": #"{"attachmentFolderPath":"./Pictures"}"#
        ])
        let lecture = try VaultPath("Archive/Lecture.md"), firstPhoto = try VaultPath("Course/Pictures/Photo.png")
        try await waitUntil { workspace.hasCompletedIndexScan }
        await workspace.move(try VaultPath("Course/Lecture.md"), to: lecture)
        try await testBed.open(lecture.rawValue, in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        let isSaved = await workspace.saveAttachment(Data("second".utf8), stem: "Photo", fileExtension: "png", into: note)
        XCTAssertTrue(isSaved)
        try await note.save()

        let secondPhoto = try XCTUnwrap(try FileManager.default.contentsOfDirectory(atPath: vault.appendingPathComponent("Archive/Pictures").path).first)
        XCTAssertNotEqual(secondPhoto, "Photo.png")
        XCTAssertTrue(note.text.contains("![[Photo.png]]") && note.text.contains("![[\(secondPhoto)]]"), note.text)
        let index = try XCTUnwrap(workspace.index)
        try await index.refresh(paths: [lecture, try VaultPath("Archive/Pictures/" + secondPhoto)], root: vault)
        let shown = try await index.resolve("Photo.png", from: lecture).first
        XCTAssertEqual(shown, firstPhoto)

        // Several at once go on counting: the next was "Photo 1 1.png".
        for number in 2...3 { workspace.saveAttachmentInOrder(Data("\(number)".utf8), stem: "Photo", fileExtension: "png", into: note, at: NSRange(location: 0, length: 0)) }
        try await workspace.saveOpenDocuments()
        for number in 1...3 {
            XCTAssertTrue(note.text.contains("![[Photo \(number).png]]"), note.text)
            XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Archive/Pictures/Photo \(number).png").path))
        }
    }

    /// They took any name that was free in their own folder, and the older note showed them.
    func testACoverFromFilesAndANewStickerDoNotTakeThatNameEither() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            "Archive/Lecture.md": "![[Photo.png]]\n", "Course/Pictures/Photo.png": "first",
            ".obsidian/app.json": #"{"attachmentFolderPath":"./Pictures"}"#
        ])
        try await waitUntil { workspace.hasCompletedIndexScan }
        let lecture = try VaultPath("Archive/Lecture.md"), firstPhoto = try VaultPath("Course/Pictures/Photo.png")
        try await testBed.open(lecture.rawValue, in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession), index = try XCTUnwrap(workspace.index)
        let stickers = try XCTUnwrap(workspace.makeStickerCollection())
        let sticker = try await stickers.save(named: "Photo") { Data("sticker".utf8) }
        XCTAssertEqual(sticker.name, "Photo 1.png")
        let shownBesideTheSticker = try await index.resolve("Photo.png", from: lecture).first
        XCTAssertEqual(shownBesideTheSticker, firstPhoto)

        let outsideFile = try TemporaryVault.make(files: ["Photo.png": "cover"], for: self).location(of: "Photo.png")
        await workspace.importCover(from: outsideFile, for: note)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertTrue(note.text.contains("Photo 1.png") && !note.text.contains("Pictures/Photo.png"), note.text)
        XCTAssertTrue(note.text.hasSuffix("![[Photo.png]]\n"), note.text)
        let copy = try VaultPath("Archive/Pictures/Photo 1.png")
        try await waitUntil { try await index.fileEntries().contains { entry in entry.path == copy } }
        let shownBesideTheCover = try await index.resolve("Photo.png", from: lecture).first
        XCTAssertEqual(shownBesideTheCover, firstPhoto)
    }

    /// Quitting gives a move five seconds and then goes on with the texts in drafts, which hold no picture.
    func testQuittingWaitsForAPicturePastedDuringALongMove() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Lecture.md": "Text\n", "Other.md": "Other\n"])
        try await testBed.open("Course/Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        let isSafeBefore = await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: false)
        XCTAssertTrue(isSafeBefore)

        let heldSaves = workspace.holdSavesOfOpenNotes(inside: try VaultPath("Course"))
        workspace.saveAttachmentInOrder(Data("picture".utf8), stem: "Photo", fileExtension: "png", into: note, at: NSRange(location: 0, length: 0))
        let isSafeDuringTheMove = await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: false)
        XCTAssertFalse(isSafeDuringTheMove, "The picture is in no file yet.")
        heldSaves.release()
        try await workspace.saveOpenDocuments()

        let isSafeAfterwards = await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: false)
        XCTAssertTrue(isSafeAfterwards, "A picture in its file holds nothing up.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Photo.png").path))
        XCTAssertTrue(try String(contentsOf: vault.appendingPathComponent("Course/Lecture.md"), encoding: .utf8).contains("Photo.png"))
    }

    func testSavingEverythingWaitsForAPicturePastedIntoANoteThatWasLeftSince() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text\n", "Other.md": "Other\n"])
        try await testBed.open("Lecture.md", in: workspace)
        let note = try XCTUnwrap(workspace.markdownSession)
        let heldSaves = workspace.holdSavesOfOpenNotes(inside: try VaultPath("Lecture.md"))
        workspace.saveAttachmentInOrder(Data("picture".utf8), stem: "Photo", fileExtension: "png", into: note, at: NSRange(location: 0, length: 0))
        heldSaves.release()
        for tabID in Array(workspace.tabDocuments.keys) { workspace.tabDocuments[tabID] = nil }
        try await workspace.saveOpenDocuments()

        XCTAssertTrue(workspace.attachmentSavesUnderWay.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Photo.png").path))
    }
}
