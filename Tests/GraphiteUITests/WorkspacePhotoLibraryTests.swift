/**
 * File: WorkspacePhotoLibraryTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Save All Images to Photos and Save Image to Photos in a workspace, over a photo library that answers as
 *              each test sets it up: what goes and under which date, what is asked and when, what the person is told,
 *              a second save refused while one runs, and which menus offer the saves.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 21/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// A note's embedded images go to the photo library each once, with their files' own bytes; the vault is only read, and
/// access is asked only when there is an image to add.
@MainActor
final class WorkspacePhotoLibraryTests: XCTestCase {
    private var device: IsolatedWorkspaceDevice!
    private var photoLibrary: FakePhotoLibrary!
    private let beachData = Data([0x89, 0x50, 0x4E, 0x47, 0x0A])
    private let lectureData = Data([0xFF, 0xD8, 0xFF, 0x0B])
    private let tripNote = """
        # Trip
        ![[Attachments/beach.png]]

        From the lecture: ![](lecture.jpg)

        ![[Attachments/beach.png]]
        ![[Drawings/diagram.svg]]
        ![[missing.png]]

        """

    override func setUp() async throws {
        device = try IsolatedWorkspaceDevice.make(for: self)
        useLibrary(FakePhotoLibrary(access: .notAsked))
    }

    /// The library the workspaces made from here on save to: a Mac test's device has none of its own.
    private func useLibrary(_ library: FakePhotoLibrary) {
        photoLibrary = library
        device.photoLibrary = library
    }

    /// A workspace showing `noteText` as `Note.md`, beside two images and an SVG drawing; no file is named `missing.png`.
    private func openedNote(_ noteText: String) async throws -> (WorkspaceModel, MarkdownSession, TemporaryVault) {
        let vault = try TemporaryVault.make(prefix: "PhotoLibraryVault",
                                            files: ["Note.md": noteText, "Drawings/diagram.svg": "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"], for: self)
        try vault.writeFile("Attachments/beach.png", data: beachData)
        try vault.writeFile("lecture.jpg", data: lectureData)
        let workspace = device.makeWorkspace()
        try await workspace.openFolderAsVault(vault.root)
        await workspace.open(try VaultPath("Note.md"))
        return (workspace, try XCTUnwrap(workspace.markdownSession), vault)
    }

    func testEveryImageTheNoteEmbedsGoesToThePhotoLibraryOnceWithItsFilesBytes() async throws {
        let (workspace, session, vault) = try await openedNote(tripNote)

        await workspace.saveEmbeddedImagesToPhotoLibrary(from: session)

        let addedPictures = await photoLibrary.addedPictures
        XCTAssertEqual(addedPictures.map(\.fileName), ["beach.png", "lecture.jpg"])
        XCTAssertEqual(addedPictures.map(\.pictureData), [beachData, lectureData])
        let questionCount = await photoLibrary.questionCount
        XCTAssertEqual(questionCount, 1, "Access is asked at the first save.")
        XCTAssertNotNil(workspace.notice, "A banner says how many images went and what was left out.")
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(try vault.readText(at: "Note.md"), tripNote, "The note is only read.")
    }

    func testAPictureThatRecordsNoDateIsFiledUnderItsVaultFilesDate() async throws {
        let (workspace, session, vault) = try await openedNote("![[Attachments/beach.png]]\n")
        let drawnDate = Date(timeIntervalSince1970: 1_600_000_000), editedDate = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.creationDate: drawnDate, .modificationDate: editedDate],
                                              ofItemAtPath: vault.root.appendingPathComponent("Attachments/beach.png").path)

        await workspace.saveEmbeddedImagesToPhotoLibrary(from: session)

        let addedPictures = await photoLibrary.addedPictures
        XCTAssertEqual(addedPictures.map(\.creationDate), [drawnDate],
                       "Its bytes record no date, so Photos files it under the day the file was made, not the day it was saved.")
    }

    func testANoteWithNoImagePhotosTakesAsksNothing() async throws {
        let (workspace, session, _) = try await openedNote("# Diagrams\nOnly a drawing: ![[Drawings/diagram.svg]]\n")

        await workspace.saveEmbeddedImagesToPhotoLibrary(from: session)

        let questionCount = await photoLibrary.questionCount
        XCTAssertEqual(questionCount, 0, "Nothing is asked when there is nothing to add.")
        let addedPictures = await photoLibrary.addedPictures
        XCTAssertEqual(addedPictures, [])
        XCTAssertNotNil(workspace.notice, "A banner says the note has no image Photos takes.")
    }

    func testRefusedAccessAddsNothingAndIsExplained() async throws {
        useLibrary(FakePhotoLibrary(access: .notAsked, answer: .refused))
        let (workspace, session, _) = try await openedNote(tripNote)

        await workspace.saveEmbeddedImagesToPhotoLibrary(from: session)

        let addedPictures = await photoLibrary.addedPictures
        XCTAssertEqual(addedPictures, [])
        XCTAssertNotNil(workspace.errorMessage, "An alert says how to allow it.")
    }

    /// The Mac offers no Save All Images to Photos: its sandbox has no photo-library entitlement (`SEC-01`), so its live
    /// services carry no photo library, and a workspace without one does not save to it (the File submenu then has no entry).
    func testTheMacHasNoPhotoLibraryAndAWorkspaceWithoutOneOffersNoSave() {
        #if os(macOS)
        XCTAssertNil(ProcessServices.livePhotoLibrary(), "The Mac's live services have no photo library.")
        #endif
        XCTAssertTrue(device.makeWorkspace().savesImagesToPhotoLibrary, "A device with a photo library offers the save.")
        let defaults = device.defaults
        let servicesWithoutLibrary = ProcessServices(defaults: defaults, applicationFolders: device.applicationFolders, calendarStore: device.calendarStore,
                                                     photoLibrary: nil) { startRefusal in
            ReadAloudController(session: ReadAloudSession(speech: PenTestSpeech(), preferences: defaults), preferences: defaults, startRefusal: startRefusal)
        }
        XCTAssertFalse(WorkspaceModel(processServices: servicesWithoutLibrary, clock: LiveApplicationClock()).savesImagesToPhotoLibrary)
    }

    func testAnImageThePhotoLibraryRefusesIsReportedAndTheOthersStillGo() async throws {
        useLibrary(FakePhotoLibrary(access: .granted, refusedFileNames: ["lecture.jpg"]))
        let (workspace, session, _) = try await openedNote(tripNote)

        await workspace.saveEmbeddedImagesToPhotoLibrary(from: session)

        let addedFileNames = await photoLibrary.addedPictures.map(\.fileName)
        XCTAssertEqual(addedFileNames, ["beach.png"])
        XCTAssertNotNil(workspace.notice, "A banner says how many images went.")
        XCTAssertNotNil(workspace.errorMessage, "An alert names the image Photos did not take.")
    }

    func testSaveImageToPhotosAddsThatPictureAlone() async throws {
        let (workspace, _, _) = try await openedNote(tripNote)

        await workspace.savePictureToPhotoLibrary(try VaultPath("lecture.jpg"))

        let addedPictures = await photoLibrary.addedPictures
        XCTAssertEqual(addedPictures.map(\.fileName), ["lecture.jpg"])
        XCTAssertEqual(addedPictures.map(\.pictureData), [lectureData])
        XCTAssertNotNil(workspace.notice, "A banner says it went.")
    }

    /// A second save while one runs added the images again; it is refused, whichever of the two saves it is, and saving
    /// works again once the first is over.
    func testASecondSaveWhileOneRunsAddsNothingAndSaysSo() async throws {
        let firstPictureOffered = expectation(description: "The first save hands its first picture over")
        firstPictureOffered.assertForOverFulfill = false
        let (letGo, continuation) = AsyncStream.makeStream(of: Void.self)
        useLibrary(FakePhotoLibrary(access: .granted, waitBeforeTaking: {
            firstPictureOffered.fulfill()
            for await _ in letGo {} // Until the stream is finished, and at once after that.
        }))
        let (workspace, session, _) = try await openedNote(tripNote)
        let firstSave = Task { await workspace.saveEmbeddedImagesToPhotoLibrary(from: session) }
        await fulfillment(of: [firstPictureOffered], timeout: 5)

        await workspace.saveEmbeddedImagesToPhotoLibrary(from: session)
        XCTAssertEqual(workspace.notice, PhotoLibrarySaveWording.alreadySavingNotice)
        workspace.notice = nil
        await workspace.savePictureToPhotoLibrary(try VaultPath("lecture.jpg"))
        XCTAssertEqual(workspace.notice, PhotoLibrarySaveWording.alreadySavingNotice)

        continuation.finish()
        await firstSave.value
        let addedFileNames = await photoLibrary.addedPictures.map(\.fileName)
        XCTAssertEqual(addedFileNames, ["beach.png", "lecture.jpg"], "Each image once, by the first save.")

        await workspace.savePictureToPhotoLibrary(try VaultPath("lecture.jpg"))
        let countAfterTheNextSave = await photoLibrary.addedPictures.count
        XCTAssertEqual(countAfterTheNextSave, 3, "The next save goes once the first is over.")
    }

    // MARK: The menus

    private func fileMenu(of session: MarkdownSession, in workspace: WorkspaceModel) -> NoteFileMenu {
        NoteFileMenu(path: session.path, openingLink: "", vaultRoot: nil, showFileRecovery: {}, saveImagesToPhotos: workspace.saveNoteImagesCommand(for: session),
                     move: {}, delete: {})
    }

    private func paletteCommandIdentifiers(of workspace: WorkspaceModel) -> [String] {
        let window = WindowActions(showQuickSwitcher: {}, showSettings: {}, showVaultManager: {}, toggleLinksInspector: {}, toggleSidebar: {}, showSidebar: {},
                                   showLinksInspector: {}, create: { _ in }, showTemplatePicker: {}, showTabOverview: {}, toggleFocusMode: {})
        return WorkspaceCommandList.commands(for: workspace, window: window).map(\.id)
    }

    func testWithAPhotoLibraryTheFileMenuThePaletteAndAPictureOfferTheSaves() async throws {
        let (workspace, session, _) = try await openedNote(tripNote)

        XCTAssertEqual(fileMenu(of: session, in: workspace).entries,
                       [.location, .pdf, .saveImagesToPhotos, .saveAsTemplate, .present, .fileRecovery, .divider, .move, .delete])
        XCTAssertTrue(paletteCommandIdentifiers(of: workspace).contains("save-images-to-photos"))
        XCTAssertNotNil(workspace.savePictureToPhotos)
    }

    /// The Mac's: its workspaces have no photo library, in the app and in the tests.
    func testWithoutAPhotoLibraryNoMenuOffersASave() async throws {
        device.photoLibrary = nil
        let (workspace, session, _) = try await openedNote(tripNote)

        XCTAssertEqual(fileMenu(of: session, in: workspace).entries, [.location, .pdf, .saveAsTemplate, .present, .fileRecovery, .divider, .move, .delete])
        XCTAssertFalse(paletteCommandIdentifiers(of: workspace).contains("save-images-to-photos"))
        XCTAssertNil(workspace.savePictureToPhotos)
    }

    func testTheMacsTestDevicesHaveNoPhotoLibrary() throws {
        let freshDevice = try IsolatedWorkspaceDevice.make(for: self)
        #if os(macOS)
        XCTAssertNil(freshDevice.photoLibrary, "As the app on the Mac, so a test there sees the menus the Mac shows.")
        #else
        XCTAssertNotNil(freshDevice.photoLibrary)
        #endif
    }
}
