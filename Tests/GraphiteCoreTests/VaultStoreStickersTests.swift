/**
 * File: VaultStoreStickersTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Listing the vault's stickers folder, which says why it cannot be read, and saving a sticker in it: under
 *              a free name, never over another file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class VaultStoreStickersTests: XCTestCase {
    private let pngData = Data("made-up picture".utf8)

    private func makeStore(files: [String: String] = [:]) throws -> (VaultStore, TemporaryVault) {
        let vault = try TemporaryVault.make(prefix: "Stickers", files: files, for: self)
        return (VaultStore(root: vault.root), vault)
    }

    func testAVaultWithoutTheFolderHasNoStickersAndListingMakesNone() async throws {
        let (store, vault) = try makeStore(files: ["Note.md": "text"])
        let stickers = try await store.stickers(in: StickerListing.defaultFolder, lastUsedNames: ["Star.png"])
        XCTAssertEqual(stickers, [])
        XCTAssertFalse(vault.fileExists(at: "Stickers"), "The folder is made by the first sticker saved.")
    }

    func testPicturesPutInTheFolderByHandAreStickersAndThoseInItsFoldersAreNot() async throws {
        let (store, _) = try makeStore(files: ["Stickers/Star.png": "png", "Stickers/Arrow.jpg": "jpg", "Stickers/.Hidden.png": "png",
                                               "Stickers/Old/Heart.png": "png", "Other/Photo.png": "png"])
        let stickers = try await store.stickers(in: StickerListing.defaultFolder, lastUsedNames: ["Star.png"])
        XCTAssertEqual(stickers.map(\.rawValue), ["Stickers/Star.png", "Stickers/Arrow.jpg"])
    }

    func testAFileThatHasTheFoldersNameHoldsNoStickers() async throws {
        let (store, _) = try makeStore(files: ["Stickers": "text"])
        let stickers = try await store.stickers(in: StickerListing.defaultFolder, lastUsedNames: [])
        XCTAssertEqual(stickers, [])
    }

    func testAFolderThatIsThereAndCannotBeReadIsAFailureAndNotAnEmptyFolder() async throws {
        let (store, vault) = try makeStore(files: ["Stickers/Star.png": "png"])
        let folder = vault.location(of: "Stickers")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // So the vault can be removed.
        do {
            let stickers = try await store.stickers(in: StickerListing.defaultFolder, lastUsedNames: [])
            XCTFail("A locked folder read as \(stickers).")
        } catch {}
    }

    func testTheUnknownReadingErrorCountsAsNoFolderOnlyWhereThereIsNone() throws {
        let (_, vault) = try makeStore(files: ["Stickers/Star.png": "png", "Note": "text"])
        let unknown = CocoaError(.fileReadUnknown)
        XCTAssertFalse(VaultFolderReader.isMissing(StickerListing.defaultFolder, in: vault.root, error: unknown), "The folder is there, so its reading failed.")
        XCTAssertTrue(VaultFolderReader.isMissing(try VaultPath("Note"), in: vault.root, error: unknown), "A file has the name.")
        XCTAssertTrue(VaultFolderReader.isMissing(try VaultPath("Elsewhere"), in: vault.root, error: unknown))
        XCTAssertTrue(VaultFolderReader.isMissing(StickerListing.defaultFolder, in: vault.root, error: CocoaError(.fileReadNoSuchFile)))
        XCTAssertFalse(VaultFolderReader.isMissing(StickerListing.defaultFolder, in: vault.root, error: CocoaError(.fileReadNoPermission)))
    }

    func testAnEndingTypedWithTheNameIsTheFilesOwn() async throws {
        for (typedName, fileName) in [("Star.png", "Star.png"), (" Heart.PNG ", "Heart.png"), (".png", "Sticker.png"), ("Arrow.jpg", "Arrow.jpg.png")] {
            let (store, vault) = try makeStore()
            let sticker = try await store.saveSticker(pngData, named: typedName, in: StickerListing.defaultFolder)
            XCTAssertEqual(sticker.rawValue, "Stickers/\(fileName)", "Typed “\(typedName)”.")
            XCTAssertTrue(vault.fileExists(at: sticker.rawValue))
        }
    }

    func testAStickerIsSavedUnderAFreeNameAndNeverReplacesAFile() async throws {
        let (store, vault) = try makeStore()
        let first = try await store.saveSticker(pngData, named: "  Star ", in: StickerListing.defaultFolder)
        XCTAssertEqual(first.rawValue, "Stickers/Star.png")
        let otherData = Data("another made-up picture".utf8)
        let second = try await store.saveSticker(otherData, named: "Star", in: StickerListing.defaultFolder)
        XCTAssertNotEqual(second, first)
        XCTAssertEqual(second.parent, StickerListing.defaultFolder)
        XCTAssertEqual(try Data(contentsOf: vault.location(of: first.rawValue)), pngData)
        XCTAssertEqual(try Data(contentsOf: vault.location(of: second.rawValue)), otherData)
    }

    func testABlankNameIsStickerAndTheVaultFolderItselfCanHoldThem() async throws {
        let (store, vault) = try makeStore()
        let sticker = try await store.saveSticker(pngData, named: " ", in: .root)
        XCTAssertEqual(sticker.rawValue, "Sticker.png")
        XCTAssertTrue(vault.fileExists(at: "Sticker.png"))
    }

    func testANameThatIsNoFileNameOrBreaksLinksIsRefusedAndNothingIsWritten() async throws {
        let (store, vault) = try makeStore()
        for name in ["Stars/Red", ".Star"] {
            do {
                _ = try await store.saveSticker(pngData, named: name, in: StickerListing.defaultFolder)
                XCTFail("“\(name)” was saved.")
            } catch let refusal as StickerSavingRefusal {
                guard case .unusableName(let reason) = refusal else { return XCTFail("\(refusal)") }
                XCTAssertFalse(reason.isEmpty)
            }
        }
        do {
            _ = try await store.saveSticker(pngData, named: "Star #1", in: StickerListing.defaultFolder)
            XCTFail("A name with # was saved.")
        } catch let refusal as StickerSavingRefusal {
            XCTAssertEqual(refusal, .nameBreaksLinks)
        }
        XCTAssertFalse(vault.fileExists(at: "Stickers"))
    }
}
