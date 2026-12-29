/**
 * File: WorkspacePictureRemovalTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Remove from Note and Delete Picture…: what each changes, the question, one Undo for both the file and its
 *              place in the note, and where the two commands stand in a menu.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// Docs/Inline-images-todo.md section 3.
@MainActor
final class WorkspacePictureRemovalTests: XCTestCase {
    private static let noteText = "Text.\n\n![[Boat.png]] ![[Tent.png]]\n\nMore.\n\n![[Tent.png|100]]\n\nEnd.\n"
    private static let noteWithoutTent = "Text.\n\n![[Boat.png]]\n\nMore.\n\nEnd.\n"

    private func openNote(_ text: String = WorkspacePictureRemovalTests.noteText) async throws -> (WorkspaceModel, MarkdownSession) {
        let vault = try TemporaryVault.make(prefix: "PictureRemoval", files: ["Note.md": text, "Other.md": "![[Tent.png]]\n", "Third.md": "[[Tent.png]]\n"],
                                            for: self).root
        for name in ["Boat.png", "Tent.png"] { try Data([0x89, 0x50, 0x4E, 0x47]).write(to: vault.appendingPathComponent(name)) }
        let indexFolder = try TemporaryVault.make(prefix: "PictureRemovalIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault)
        workspace.store = VaultStore(root: vault)
        workspace.index = index
        workspace.indexScan.hasFinished = true
        workspace.vaultSettings.deletionMethod = .vaultTrash
        let note = try VaultPath("Note.md")
        await workspace.open(note, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: note))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .livePreview
        return (workspace, session)
    }

    func testRemoveTakesOnlyThatPictureAndOneUndoBringsItBack() async throws {
        let (workspace, session) = try await openNote()
        let tent = try VaultPath("Tent.png")
        let location = (session.text as NSString).range(of: "![[Tent.png]]").location
        workspace.pictureRemovalActions(for: session).remove(tent, location)
        XCTAssertEqual(session.text, Self.noteText.replacingOccurrences(of: " ![[Tent.png]]", with: ""))
        XCTAssertTrue(workspace.isInVault(tent), "The file stays.")
        XCTAssertNil(workspace.deletionQuestions.picture, "Nothing is asked.")
        let offer = try XCTUnwrap(workspace.fileUndo.offer)
        XCTAssertEqual(offer.message, "Removed “Tent.png” from the note")
        XCTAssertTrue(workspace.isOfferForPictureOfOpenNote(offer))

        await workspace.undoLastFileAction()
        XCTAssertEqual(session.text, Self.noteText)
        XCTAssertNil(workspace.fileUndo.offer)
    }

    func testDeleteAsksFirstAndSaysWhoElseUsesThePicture() async throws {
        let (workspace, session) = try await openNote()
        await workspace.askToDeletePicture(try VaultPath("Tent.png"), shownIn: session)
        let question = try XCTUnwrap(workspace.deletionQuestions.picture)
        XCTAssertEqual(question.otherNoteCount, 2, "The note itself is not counted.")
        XCTAssertEqual(question.message(for: .vaultTrash), "2 other notes use this picture. It goes to the vault's .trash folder.")
        XCTAssertEqual(session.text, Self.noteText, "Asking changes nothing.")
        XCTAssertTrue(workspace.isInVault(question.picture))

        await workspace.askToDeletePicture(try VaultPath("Boat.png"), shownIn: session)
        XCTAssertEqual(workspace.deletionQuestions.picture?.message(for: .permanent),
                       "No other note uses this picture. It is deleted for good. This cannot be undone.")
    }

    func testDeletingTakesTheFileAndEveryEmbedAndOneUndoBringsBothBack() async throws {
        let (workspace, session) = try await openNote()
        let tent = try VaultPath("Tent.png")
        await workspace.deletePicture(PictureDeletionQuestion(picture: tent, note: session.path, otherNoteCount: 2))
        XCTAssertFalse(workspace.isInVault(tent))
        XCTAssertEqual(session.text, Self.noteWithoutTent)
        let offer = try XCTUnwrap(workspace.fileUndo.offer)
        XCTAssertEqual(offer.message, "Deleted “Tent.png”")
        XCTAssertEqual(offer.action.historyName, "Delete “Tent.png”")
        XCTAssertTrue(workspace.isOfferForPictureOfOpenNote(offer))

        await workspace.undoLastFileAction()
        XCTAssertTrue(workspace.isInVault(tent))
        XCTAssertEqual(session.text, Self.noteText)
    }

    func testWhatIsTypedAfterARemovalStaysWhenThePictureComesBack() throws {
        let removed = RemovedPicture(picture: try VaultPath("Tent.png"), note: try VaultPath("Note.md"),
                                     textBefore: "One.\n\n![[Tent.png]]\n\nTwo.\n", textAfter: "One.\n\nTwo.\n")
        XCTAssertEqual(removed.puttingBack(into: "One, typed.\n\nTwo.\n"), "One, typed.\n\n![[Tent.png]]\n\nTwo.\n")
        XCTAssertEqual(removed.puttingBack(into: "One.\n\nTwo.\nThree.\n"), "One.\n\n![[Tent.png]]\n\nTwo.\nThree.\n")
        XCTAssertEqual(removed.puttingBack(into: removed.textBefore), removed.textBefore, "Undo in the note was first.")
        XCTAssertNil(removed.puttingBack(into: "Something else.\n"), "The place is gone.")
    }

    func testAMenuEndsWithWhatTakesThePictureAwayAfterEditSource() throws {
        let menu = RenderedBlockEditSourceMenu(revealSource: {})
        var chosen: [String] = []
        let actions = PictureRemovalActions(remove: { path, location in chosen.append("remove \(path.name) \(location)") },
                                            delete: { path in chosen.append("delete \(path.name)") })
        let picture = try VaultPath("Tent.png")
        let items = actions.menuItems(for: picture, embeddedAt: 7)
        XCTAssertEqual(items.map(\.isDestructive), [false, true])
        items.forEach { item in item.action?() }
        XCTAssertEqual(chosen, ["remove Tent.png 7", "delete Tent.png"])

        menu.context.pictureItemsAtPoint = { _ in [RenderedBlockMenuItem(title: "Copy Image")] }
        menu.context.removalItemsAtPoint = { _ in items }
        #if os(macOS)
        let titles = menu.makeMenu(at: .zero).items.map { item in item.isSeparatorItem ? "-" : item.title }
        XCTAssertEqual(titles, ["Copy Image", "-", "Edit Source", "-", "Remove from Note", "Delete Picture…"])
        XCTAssertEqual(menu.makeMenu(at: nil).items.map(\.title), ["Edit Source"])
        #else
        XCTAssertEqual(menu.makeMenu(at: .zero).children.map { child in (child as? UIMenu)?.children.map(\.title) ?? [child.title] },
                       [["Copy Image"], ["Edit Source"], ["Remove from Note", "Delete Picture…"]])
        #endif
    }

    func testTheViewerOffersRemovalOnlyForAPictureOfTheNoteBeingWritten() async throws {
        let (workspace, session) = try await openNote()
        workspace.pictureActions(for: session).viewImage(try VaultPath("Boat.png"))
        try await waitUntil("the note's pictures") { workspace.viewedImageGallery?.current.noteLocation != nil }
        XCTAssertNotNil(workspace.removalOfViewedPicture()?.remove)
        workspace.viewedImageGallery?.step(by: 1)
        XCTAssertNotNil(workspace.removalOfViewedPicture())
        XCTAssertNil(workspace.removalOfViewedPicture()?.remove, "Shown twice in the note: the viewer cannot tell which one is meant.")
        session.viewMode = .reading
        XCTAssertNil(workspace.removalOfViewedPicture(), "A note being read offers nothing that takes a picture away.")

        session.viewMode = .livePreview
        workspace.viewedImageGallery?.step(by: -1)
        workspace.removalOfViewedPicture()?.remove?()
        XCTAssertNil(workspace.viewedImage, "The viewer closes, and the note shows what changed.")
        XCTAssertFalse(session.text.contains("Boat.png"))
    }
}
