/**
 * File: PropertyPictureWritingTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Pictures chosen, picked in Photos or Files, or pasted for a property are saved where the vault keeps
 *              attachments and linked in it once, in the note as it is then; and what opens after the picture picker.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import UniformTypeIdentifiers
import GraphiteCore
import GraphiteIndex
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class PropertyPictureWritingTests: XCTestCase {
    private let bed = WorkspaceModelTestBed()
    private let photo = Data([0xFF, 0xD8, 0xFF, 0xE0])

    override func tearDown() async throws {
        bed.tearDown()
        try await super.tearDown()
    }

    /// - Parameter newestFirst: Files whose times of change are set, each older than the one before.
    private func openedNote(_ text: String, alongside files: [String: String] = [:], newestFirst: [String] = []) async throws
        -> (WorkspaceModel, MarkdownSession, URL) {
        let vault = try bed.makeVault(files: files.merging(["Trip.md": text]) { _, note in note })
        for (age, name) in newestFirst.enumerated() {
            let modified = Date(timeIntervalSinceNow: -Double(age + 1) * 1_000)
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: vault.appendingPathComponent(name).path)
        }
        let workspace = try bed.isolatedDevice().makeWorkspace()
        try await workspace.openFolderAsVault(vault)
        try await waitUntil("the vault is indexed", timeoutSeconds: 20) { workspace.hasCompletedIndexScan }
        let tabID = try await bed.open("Trip.md", in: workspace)
        return (workspace, try XCTUnwrap(workspace.document(for: tabID).markdownSession), vault)
    }

    private func pick(_ key: String, several: Bool = false) -> PropertyPicturePick { PropertyPicturePick(key: key, takesSeveral: several) }

    func testAPhotoIsSavedAsAnAttachmentAndLinkedNotEmbedded() async throws {
        let (workspace, session, vault) = try await openedNote("---\ncover:\n---\nText\n")
        await workspace.add([.contents(photo, fileExtension: "jpg")], to: pick("cover"), of: session)
        XCTAssertEqual(session.text, "---\ncover: \"[[Trip cover.jpg]]\"\n---\nText\n")
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Trip cover.jpg")), photo)
        XCTAssertNil(workspace.errorMessage)
    }

    /// The person writes on while a large photo is saved: what they wrote stays, and the link goes into the property.
    func testSeveralGoIntoAListAsOneEditOfTheTextAsItIsByThen() async throws {
        let (workspace, session, _) = try await openedNote("---\nphotos:\n  - \"[[a.png]]\"\n---\nText\n", alongside: ["a.png": "", "Old/b.png": ""])
        let adding = Task {
            await workspace.add([.contents(photo, fileExtension: "jpg"), .vaultFile(try VaultPath("Old/b.png")), .contents(photo, fileExtension: "jpg")],
                                to: pick("photos", several: true), of: session)
        }
        session.text = "---\nphotos:\n  - \"[[a.png]]\"\n---\nText and more\n"
        _ = try await adding.value
        XCTAssertEqual(session.propertyValue(of: "photos"),
                       .list(["[[a.png]]", "[[Trip photos.jpg]]", "[[b.png]]", "[[Trip photos 1.jpg]]"]))
        XCTAssertTrue(session.text.hasSuffix("---\nText and more\n"))
    }

    /// A file chosen in Files that is in the vault is linked where it is; one from outside is copied under its name.
    func testAFileOfTheVaultIsNotCopied() async throws {
        let (workspace, session, vault) = try await openedNote("---\nposter:\n---\n", alongside: ["Posters/film.png": "film"])
        await workspace.add([.file(vault.appendingPathComponent("Posters/film.png"))], to: pick("poster"), of: session)
        XCTAssertEqual(session.propertyValue(of: "poster"), .text("[[film.png]]"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("film.png").path))

        let outside = try TemporaryVault.make(prefix: "OutsidePicture", files: ["beach.png": "beach"], for: self).root.appendingPathComponent("beach.png")
        await workspace.add([.file(outside)], to: pick("poster"), of: session)
        XCTAssertEqual(session.propertyValue(of: "poster"), .text("[[beach.png]]"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("beach.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path), "The file chosen stays where it was.")
    }

    func testTheNotesCoverKeepsItsOwnFormOfALink() async throws {
        let (workspace, session, _) = try await openedNote("---\nbanner:\n---\n", alongside: ["Covers/beach.png": ""])
        await workspace.add([.vaultFile(try VaultPath("Covers/beach.png"))], to: pick("banner"), of: session)
        XCTAssertEqual(session.propertyValue(of: "banner"), .text("[[Covers/beach.png]]"), "The cover plugins read the whole path.")
    }

    /// The vault's notes write a list under the name: an empty value becomes one too, with one picture chosen.
    func testAnEmptyValueBecomesAListWhereTheVaultWritesLists() async throws {
        let (workspace, session, _) = try await openedNote("---\ngallery:\n---\n",
                                                           alongside: ["Other.md": "---\ngallery:\n  - \"[[a.png]]\"\n---\n", "a.png": "", "b.png": ""])
        await workspace.add([.vaultFile(try VaultPath("b.png"))], to: pick("gallery"), of: session)
        XCTAssertEqual(session.propertyValue(of: "gallery"), .list(["[[b.png]]"]))
    }

    func testANoteClosedMeanwhileIsToldOfAndNotWritten() async throws {
        let (workspace, session, vault) = try await openedNote("---\ncover:\n---\n", alongside: ["Other.md": ""])
        try await bed.open("Other.md", in: workspace)
        XCTAssertFalse(workspace.isOpenHere(session))
        await workspace.add([.contents(photo, fileExtension: "jpg")], to: pick("cover"), of: session)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Trip cover.jpg").path), "The photo is not lost.")
        XCTAssertTrue(workspace.errorMessage?.contains("Trip cover.jpg") == true, workspace.errorMessage ?? "Nothing was said.")
        XCTAssertEqual(try bed.text(of: "Trip.md", in: vault), "---\ncover:\n---\n")
    }

    /// The cover plugins read one picture: the others dropped with it are neither linked nor saved.
    func testACoverKeepsTheFirstOfSeveralAndAnotherValueBecomesAList() async throws {
        let (workspace, session, vault) = try await openedNote("---\ncover: \"[[old.png]]\"\nposter: \"[[old.png]]\"\n---\n",
                                                               alongside: ["old.png": "", "a.png": "", "b.png": ""])
        await workspace.add([.vaultFile(try VaultPath("a.png")), .contents(photo, fileExtension: "jpg")], to: pick("cover"), of: session)
        XCTAssertEqual(session.propertyValue(of: "cover"), .text("[[a.png]]"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Trip cover.jpg").path))
        await workspace.add([.vaultFile(try VaultPath("a.png")), .vaultFile(try VaultPath("b.png"))], to: pick("poster"), of: session)
        XCTAssertEqual(session.propertyValue(of: "poster"), .list(["[[a.png]]", "[[b.png]]"]))
    }

    /// A picture lifted in the note says how the note links to it.
    func testAPictureOfTheNoteIsLinkedWhereItIs() async throws {
        let (workspace, session, vault) = try await openedNote("---\ncover:\n---\n![[b.png]]\n", alongside: ["Trips/b.png": "b"])
        let provider = NSItemProvider()
        NotePictureDragItem(target: "b.png", isWiki: true).register(on: provider)
        await PropertyFileReceiving.receive([provider], into: pick("cover"), pictures: workspace.propertyPictureAccess(for: session))
        XCTAssertEqual(session.text, "---\ncover: \"[[b.png]]\"\n---\n![[b.png]]\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.appendingPathComponent("b.png").path))
    }

    func testAPastedPictureWithoutANameIsSavedUnderTheProperty() async throws {
        let (workspace, session, vault) = try await openedNote("---\ncover:\n---\n")
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in completion(png, nil); return nil }
        await PropertyFileReceiving.receive([provider], into: pick("cover"), pictures: workspace.propertyPictureAccess(for: session))
        XCTAssertEqual(session.propertyValue(of: "cover"), .text("[[Trip cover.png]]"))
        XCTAssertEqual(try Data(contentsOf: vault.appendingPathComponent("Trip cover.png")), png)
    }

    // MARK: The picker

    func testThePicturesOfTheNoteComeInReadingOrderAndTheVaultsNewestFirst() async throws {
        let note = "---\ncover: \"[[c.png]]\"\n---\n![[Trips/b.png]]\n\n[[Lisbon]] and [the map](a.png)\n\n![[b.png]]\n"
        let (workspace, session, _) = try await openedNote(
            note, alongside: ["a.png": "", "Trips/b.png": "", "c.png": "", "d.png": "", "Lisbon.md": ""], newestFirst: ["d.png", "a.png", "Trips/b.png", "c.png"])
        let pictures = workspace.propertyPictureAccess(for: session)
        let picturesOfTheNote = await pictures.picturesOfTheNote()
        XCTAssertEqual(picturesOfTheNote.map(\.rawValue), ["c.png", "Trips/b.png", "a.png"])
        let linked = await pictures.linkedFiles("cover")
        XCTAssertEqual(linked.map(\.rawValue), ["c.png"])

        let newest = await pictures.newestPictures(nil).files.map(\.rawValue)
        XCTAssertEqual(newest, ["d.png", "a.png", "Trips/b.png", "c.png"])
        // The vault's own picture picker opened on an empty page: no file opened lately was a picture.
        let firstPage = await workspace.vaultPictures(matching: "")
        XCTAssertEqual(firstPage.map(\.rawValue), newest)
    }

    func testTheVaultsOtherNotesSayWhetherANameHoldsPictures() async throws {
        let (workspace, session, _) = try await openedNote("---\nstill:\n---\n", alongside: [
            "One.md": "---\nstill: \"[[a.png]]\"\nplace: \"[[Lisbon]]\"\n---\n", "Two.md": "---\nstill: \"[[b.png]]\"\n---\n", "Lisbon.md": "",
        ])
        let pictures = workspace.propertyPictureAccess(for: session)
        let still = await pictures.holdsPicturesInTheVault("still"), place = await pictures.holdsPicturesInTheVault("place")
        let unknown = await pictures.holdsPicturesInTheVault("unknown")
        XCTAssertEqual(still, true)
        XCTAssertEqual(place, false)
        XCTAssertNil(unknown)
    }

    func testAPhotoLibraryOpensOnlyOnceThePickerHasGone() {
        let request = PropertyPictureRequest()
        request.open(pick("cover"))
        request.close(.source(.photos))
        XCTAssertNil(request.pick)
        XCTAssertNil(request.source, "A phone shows one sheet at a time.")
        XCTAssertNil(request.pickerHasClosed())
        XCTAssertEqual(request.source, .photos)
        XCTAssertEqual(request.sourcePick, pick("cover"))
        request.closeSource()
        XCTAssertEqual(request.sourcePick, pick("cover"), "The photo arrives after the library has closed.")
    }

    func testAPickerWhoseRowIsMadeAgainStaysOpen() {
        let request = PropertyPictureRequest()
        request.open(pick("cover"))
        XCTAssertNil(request.pickerHasClosed())
        XCTAssertEqual(request.pick, pick("cover"))
    }

    func testTypeInsteadIsTakenOnceByTheRowOfTheProperty() {
        let request = PropertyPictureRequest()
        request.open(pick("cover"))
        request.close(.typing)
        XCTAssertNil(request.pickerHasClosed())
        XCTAssertNil(request.takeTypedPick(for: "source"))
        XCTAssertEqual(request.takeTypedPick(for: "cover"), pick("cover"))
        XCTAssertNil(request.takeTypedPick(for: "cover"))
    }

    /// As a field left empty does; a property that was there before stays.
    func testAPropertyJustAddedGoesAgainWhenNothingIsChosen() async throws {
        let (workspace, session, _) = try await openedNote("---\ncover:\nposter:\n---\n")
        let pictures = workspace.propertyPictureAccess(for: session)
        session.propertyEntry.requestValue(of: "poster")
        for key in ["cover", "poster"] {
            pictures.request.open(pick(key))
            pictures.request.close(.nothingChosen)
            pictures.pickerHasClosed()
        }
        XCTAssertEqual(session.text, "---\ncover:\n---\n")
    }
}
