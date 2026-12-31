/**
 * File: PictureNamingTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: A picture's name in the viewer and in a picture's menu: the commands offered, the name while it is typed, and a
 *              rename that keeps the viewer on its picture with every place in the note right.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// Docs/Inline-images-todo.md section 5.
@MainActor
final class PictureNamingTests: XCTestCase {
    private static let noteText = "Text.\n\n![[Boat.png]] ![[Tent.png]]\n\nMore [[Boat.png|the boat]].\n\n![[Lake.png]]\n"

    // MARK: The commands

    private func pictureActions(naming: PictureNameActions?) -> ReadingImageActions {
        var actions = ReadingImageActions(providerIdentity: ObjectIdentifier(self), viewImage: { _ in }, editDrawing: nil)
        actions.saveToPhotos = { _ in }
        actions.naming = naming
        return actions
    }

    func testAHeldPictureOffersCopyWithLinkAndNameThenRenameAndCover() throws {
        let picture = try VaultPath("Boat.png")
        var performed: [String] = []
        let withoutCover = PictureNameActions(copyLink: { path in performed.append("link \(path.name)") }, copyName: { path in performed.append("name \(path.name)") },
                                              rename: { path in performed.append("rename \(path.name)") }, useAsCover: nil)
        let withCover = PictureNameActions(copyLink: withoutCover.copyLink, copyName: withoutCover.copyName, rename: withoutCover.rename,
                                           useAsCover: { path in performed.append("cover \(path.name)") })
        let actions = pictureActions(naming: withCover)
        let shownImage = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let items = actions.blockMenuItems(for: ZoomablePictureFrame(path: picture, frame: .zero, isEditableDrawing: false,
                                                                     shownImage: shownImage))
        XCTAssertEqual(items.map(\.title), ["Zoom In", "Save Image to Photos", "Copy", "Rename…", "Use as Banner"])
        XCTAssertEqual(items[2].children.map(\.title), ["Image", "Link", "Name"])
        items[2].children.dropFirst().forEach { item in item.action?() }
        items.suffix(2).forEach { item in item.action?() }
        XCTAssertEqual(performed, ["link Boat.png", "name Boat.png", "rename Boat.png", "cover Boat.png"])

        XCTAssertEqual(actions.offeredCommands(for: picture).map(actions.title(of:)),
                       ["Zoom In", "Save Image to Photos", "Copy Link", "Copy Name", "Rename…", "Use as Banner"], "VoiceOver's actions say the whole command.")
        let read = pictureActions(naming: withoutCover)
        XCTAssertEqual(read.offeredCommands(for: picture), [.zoomIn, .saveToPhotos, .copyLink, .copyName, .rename])
        let link = try XCTUnwrap(GraphiteOpenLink.zoomedImageLink(path: picture))
        XCTAssertEqual(read.textLinkInteractions().menuItems(link).map(\.title), ["Zoom In", "Save Image to Photos", "Copy Link", "Copy Name", "Rename…"])
        XCTAssertNotEqual(read, actions, "Views that read the actions are told that the cover can be edited now.")
        XCTAssertNotEqual(read, pictureActions(naming: nil))
    }

    func testAPictureWithoutANameToChangeKeepsCopyImage() throws {
        let menu = PictureMenuOrder([.zoomIn, .saveToPhotos])
        XCTAssertEqual(menu.beforeCopies, [.zoomIn, .saveToPhotos])
        XCTAssertTrue(menu.copies.isEmpty && menu.afterCopies.isEmpty)
    }

    // MARK: The name while it is typed

    func testANameThatCannotBeUsedIsSaidUntilItIsChangedAndTheTypedNameStays() async throws {
        let picture = try VaultPath("Trips/Boat.png")
        let naming = PictureNaming()
        naming.type("Lost")
        XCTAssertEqual(naming.typedName, "", "Nothing is typed before Rename….")
        naming.begin(renaming: picture)
        XCTAssertEqual(naming.typedName, "Boat")
        naming.type("Tent")
        await naming.finish(renaming: picture, problem: { name in "“\(name)” is taken." }, rename: { _ in XCTFail("Not renamed."); return true })
        XCTAssertEqual(naming.problem, "“Tent” is taken.")
        XCTAssertEqual(naming.typedName, "Tent")
        naming.type("Tents")
        XCTAssertNil(naming.problem)
        XCTAssertTrue(naming.isUnderWay)

        var renames: [String] = []
        await naming.finish(renaming: picture, problem: { _ in nil }, rename: { name in
            renames.append(name)
            naming.type("Typed meanwhile")
            naming.cancel()
            XCTAssertEqual(naming.stage, .renaming, "A rename that has begun goes on.")
            return false
        })
        XCTAssertEqual(naming.stage, .typing(problem: nil), "Refused, or its question cancelled: the field stays.")
        XCTAssertEqual(naming.typedName, "Tents")
        naming.type(" Tents.PNG ")
        await naming.finish(renaming: picture, problem: { _ in nil }, rename: { name in renames.append(name); return true })
        XCTAssertEqual(renames, ["Tents", "Tents"], "An extension typed after the name is dropped.")
        XCTAssertEqual(naming.stage, .shown)
    }

    func testTheSameNameAndAnEmptyOneRenameNothing() async throws {
        let picture = try VaultPath("Boat.png")
        for typed in ["Boat", "Boat.png", "  "] {
            let naming = PictureNaming()
            naming.begin(renaming: picture)
            naming.type(typed)
            await naming.finish(renaming: picture, problem: { _ in nil }, rename: { _ in XCTFail("Renamed to “\(typed)”."); return true })
            XCTAssertEqual(naming.stage, .shown)
        }
    }

    // MARK: Renaming in the viewer

    private func openNote(_ text: String = PictureNamingTests.noteText, others: [String: String] = [:]) async throws -> (WorkspaceModel, MarkdownSession) {
        let vault = try TemporaryVault.make(prefix: "PictureNaming", files: ["Note.md": text].merging(others) { note, _ in note }, for: self).root
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Trips"), withIntermediateDirectories: true)
        for name in ["Boat.png", "Tent.png", "Lake.png", "Trips/Hill.png"] {
            try Data([0x89, 0x50, 0x4E, 0x47]).write(to: vault.appendingPathComponent(name))
        }
        let indexFolder = try TemporaryVault.make(prefix: "PictureNamingIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        workspace.vaultSettings.updatesLinksAutomatically = true
        let note = try VaultPath("Note.md")
        await workspace.open(note, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: note))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        return (workspace, session)
    }

    private func view(_ name: String, of session: MarkdownSession, in workspace: WorkspaceModel) async throws {
        workspace.pictureActions(for: session).viewImage(try VaultPath(name))
        try await waitUntil("the note's pictures") { workspace.viewedImageGallery?.current.noteLocation != nil }
    }

    private func rename(to name: String, in workspace: WorkspaceModel) async throws {
        try XCTUnwrap(workspace.namingOfViewedPicture()).perform(.rename)
        workspace.viewedPicture?.naming.type(name)
        await workspace.finishRenamingViewedPicture()
    }

    func testARenameKeepsTheViewerOnThePictureWithEveryPlaceRightAndUndoFollows() async throws {
        let (workspace, session) = try await openNote()
        try await view("Boat.png", of: session, in: workspace)
        let gallery = try XCTUnwrap(workspace.viewedImageGallery)
        try await rename(to: "The little boat", in: workspace)

        XCTAssertEqual(workspace.viewedPicture?.naming.stage, .shown)
        XCTAssertEqual(session.text, "Text.\n\n![[The little boat.png]] ![[Tent.png]]\n\nMore [[The little boat.png|the boat]].\n\n![[Lake.png]]\n")
        XCTAssertEqual(workspace.viewedImage, try VaultPath("The little boat.png"))
        XCTAssertTrue(workspace.viewedImageGallery === gallery, "The viewer stays open.")
        XCTAssertEqual(gallery.pictures.map { picture in picture.path?.name }, ["The little boat.png", "Tent.png", "Lake.png"])
        XCTAssertEqual(gallery.pictures.map(\.fileLocation.lastPathComponent), ["The little boat.png", "Tent.png", "Lake.png"])
        for picture in gallery.pictures {
            let place = (session.text as NSString).range(of: "![[\(picture.fileLocation.lastPathComponent)]]").location
            XCTAssertEqual(picture.noteLocation, place, "\(picture.fileLocation.lastPathComponent) is known where the longer name moved it.")
        }

        let offer = try XCTUnwrap(workspace.fileUndo.offer)
        XCTAssertEqual(offer.message, "Renamed “Boat.png” to “The little boat.png”")
        XCTAssertTrue(try XCTUnwrap(workspace.namingOfViewedPicture()).isOfferForPictureShown(offer))
        XCTAssertFalse(workspace.isOfferForPictureOfOpenNote(offer), "The viewer has the offer while it is open.")
        await workspace.undoLastFileAction()
        XCTAssertEqual(session.text, Self.noteText)
        XCTAssertEqual(workspace.viewedImage, try VaultPath("Boat.png"))
        await gallery.reading?.value
        XCTAssertEqual(gallery.pictures.map(\.noteLocation), ["Boat", "Tent", "Lake"].map { name in
            (Self.noteText as NSString).range(of: "![[\(name).png]]").location
        })

        gallery.step(by: 2)
        let removal = try XCTUnwrap(workspace.removalOfViewedPicture()?.remove)
        try await rename(to: "The deep lake", in: workspace)
        try XCTUnwrap(workspace.removalOfViewedPicture()?.remove)()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertFalse(session.text.contains("lake"), "Removed right after the rename.")
        _ = removal
    }

    func testTheNoteOffersUndoOnceTheViewerHasClosedAndTheFileListDoesNot() async throws {
        let (workspace, session) = try await openNote()
        try await view("Tent.png", of: session, in: workspace)
        try await rename(to: "Camp", in: workspace)
        workspace.viewedImage = nil
        let offer = try XCTUnwrap(workspace.fileUndo.offer)
        XCTAssertTrue(workspace.isOfferForPictureOfOpenNote(offer))
        XCTAssertEqual(offer.note, session.path)
        await workspace.undoLastFileAction()

        await workspace.rename(try VaultPath("Tent.png"), to: "Camp")
        XCTAssertNil(try XCTUnwrap(workspace.fileUndo.offer).note, "A rename in the file list is the list's own.")
    }

    func testTakenAndUnusableNamesAreRefusedUnderTheField() async throws {
        let (workspace, session) = try await openNote()
        try await view("Boat.png", of: session, in: workspace)
        for (name, problem) in [("Tent", "A file named “Tent.png” is already in this folder."),
                                ("Boat #2", "A picture's name cannot contain # ^ [ ] or |, which would break links to it."),
                                ("a/b", "A name cannot contain any of these characters: / \\ : * ? \" < > |")] {
            try await rename(to: name, in: workspace)
            XCTAssertEqual(workspace.viewedPicture?.naming.problem, problem)
            XCTAssertEqual(workspace.viewedPicture?.naming.typedName, name)
            XCTAssertNil(workspace.errorMessage, "No alert.")
            workspace.viewedPicture?.naming.cancel()
        }
        try await rename(to: "boat", in: workspace)
        XCTAssertEqual(workspace.viewedImage?.name, "boat.png", "Capitals alone name the same file.")
    }

    func testTheTypedNameStaysWhenTheQuestionAboutLinksIsCancelledAndAnAnswerRenames() async throws {
        let (workspace, session) = try await openNote()
        workspace.vaultSettings.updatesLinksAutomatically = false
        try await view("Boat.png", of: session, in: workspace)
        let naming = try XCTUnwrap(workspace.viewedPicture?.naming)
        naming.begin(renaming: try VaultPath("Boat.png"))
        naming.type("Ship")
        let cancelled = Task { await workspace.finishRenamingViewedPicture() }
        try await waitUntil("the question") { workspace.linkUpdateQuestions.current != nil }
        XCTAssertEqual(naming.stage, .renaming)
        workspace.linkUpdateQuestions.current = nil
        await cancelled.value
        XCTAssertEqual(naming.stage, .typing(problem: nil))
        XCTAssertEqual(naming.typedName, "Ship")
        XCTAssertEqual(workspace.viewedImage?.name, "Boat.png")

        let answered = Task { await workspace.finishRenamingViewedPicture() }
        try await waitUntil("the question again") { workspace.linkUpdateQuestions.current != nil }
        let question = try XCTUnwrap(workspace.linkUpdateQuestions.current)
        await workspace.resolve(question, updatesLinks: false)
        await answered.value
        XCTAssertEqual(naming.stage, .shown)
        XCTAssertEqual(workspace.viewedImage?.name, "Ship.png")
        XCTAssertEqual(session.text, Self.noteText, "Links were left as they are.")
        XCTAssertEqual(workspace.viewedImageGallery?.pictures.count, 3, "The pictures beside it are still there to swipe to.")
        XCTAssertNil(workspace.removalOfViewedPicture(), "The note no longer embeds the renamed file, so there is nothing to take out.")
    }

    func testAMoveOfTheFolderElsewhereIsFollowed() async throws {
        let (workspace, session) = try await openNote("![[Trips/Hill.png]]\n\n![[Boat.png]]\n")
        try await view("Trips/Hill.png", of: session, in: workspace)
        await workspace.rename(try VaultPath("Trips"), to: "Travels")
        XCTAssertEqual(workspace.viewedImage, try VaultPath("Travels/Hill.png"))
        XCTAssertEqual(workspace.viewedImageGallery?.pictures.map { picture in picture.path?.rawValue }, ["Travels/Hill.png", "Boat.png"])
        await workspace.rename(session.path, to: "Journal")
        XCTAssertEqual(workspace.viewedImageNote, try VaultPath("Journal.md"))
        await workspace.viewedImageGallery?.reading?.value
        XCTAssertNotNil(workspace.removalOfViewedPicture())
    }

    func testRenameFromTheHeldPicturesMenuOpensTheViewerWithTheName() async throws {
        let (workspace, session) = try await openNote()
        workspace.pictureNameActions(for: session).rename(try VaultPath("Tent.png"))
        XCTAssertEqual(workspace.viewedImage?.name, "Tent.png")
        XCTAssertEqual(workspace.viewedPicture?.naming.typedName, "Tent")
        XCTAssertEqual(workspace.viewedPicture?.naming.stage, .typing(problem: nil))
    }

    // MARK: The cover

    func testUseAsCoverWritesThePropertyAndKeepsThePlacesOfThePictures() async throws {
        let (workspace, session) = try await openNote()
        try await view("Tent.png", of: session, in: workspace)
        let naming = try XCTUnwrap(workspace.namingOfViewedPicture())
        XCTAssertEqual(naming.commands, [.rename, .copyName, .copyLink, .useAsCover])
        naming.perform(.useAsCover)
        XCTAssertTrue(session.text.hasPrefix("---\nbanner: \"[[Tent.png]]\"\n---\n"), session.text)
        XCTAssertEqual(workspace.notice, "“Tent.png” is now the banner of “Note”.")
        await workspace.viewedImageGallery?.reading?.value
        try XCTUnwrap(workspace.removalOfViewedPicture()?.remove)()
        XCTAssertNil(workspace.errorMessage)
        XCTAssertFalse(session.text.contains("![[Tent.png]]"))
    }

    func testTheCoverIsNotOfferedWhereItCannotBeEditedNorARenameForAVideo() async throws {
        let (workspace, session) = try await openNote()
        try await view("Tent.png", of: session, in: workspace)
        session.viewMode = .reading
        XCTAssertEqual(workspace.namingOfViewedPicture()?.commands, [.rename, .copyName, .copyLink])
        XCTAssertNil(workspace.pictureNameActions(for: session).useAsCover)
        workspace.viewedImageNote = nil
        workspace.viewedImage = try VaultPath("Boat.png")
        XCTAssertEqual(workspace.namingOfViewedPicture()?.commands, [.rename, .copyName, .copyLink], "A canvas has no cover.")
        try await rename(to: "Ship", in: workspace)
        XCTAssertEqual(workspace.viewedImage?.name, "Ship.png")
        XCTAssertEqual(workspace.viewedPicture?.fileMoves.map(\.toLocation.lastPathComponent), ["Ship.png"])
        workspace.viewedImage = try VaultPath("Clip.mov")
        XCTAssertEqual(workspace.namingOfViewedPicture()?.commands, [.copyName, .copyLink])
        XCTAssertNil(PictureNaming().problem)
    }
}
