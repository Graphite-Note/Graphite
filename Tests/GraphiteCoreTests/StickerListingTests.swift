/**
 * File: StickerListingTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Which files of the stickers folder are offered, in what order, and how the last used names are kept.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class StickerListingTests: XCTestCase {
    private func entry(_ path: String, isDirectory: Bool = false) throws -> VaultEntry {
        VaultEntry(path: try VaultPath(path), isDirectory: isDirectory, size: 1, modified: .distantPast)
    }

    func testStickersAreTheFoldersPicturesWithTheLastUsedFirst() throws {
        let entries = [try entry("Stickers/Arrow.png"), try entry("Stickers/Heart.jpg"), try entry("Stickers/Star.png"), try entry("Stickers/Tick.heic")]
        let offered = StickerListing.stickers(among: entries, lastUsedNames: ["Star.png", "Gone.png", "Heart.jpg"])
        XCTAssertEqual(offered.map(\.name), ["Star.png", "Heart.jpg", "Arrow.png", "Tick.heic"], "A name whose file is gone is passed over.")
        XCTAssertEqual(StickerListing.stickers(among: entries, lastUsedNames: []).map(\.name), ["Arrow.png", "Heart.jpg", "Star.png", "Tick.heic"])
    }

    func testFoldersNotesAndVectorDrawingsAreNoStickers() throws {
        let entries = [try entry("Stickers/Old.png", isDirectory: true), try entry("Stickers/Read me.md"), try entry("Stickers/Logo.svg"),
                       try entry("Stickers/Paper.pdf"), try entry("Stickers/Star.png")]
        XCTAssertEqual(StickerListing.stickers(among: entries, lastUsedNames: ["Logo.svg"]).map(\.name), ["Star.png"])
    }

    func testAUsedNameGoesFirstOnceAndTheOldestNamesAreForgotten() {
        XCTAssertEqual(StickerListing.rememberedNames(["Star.png", "Heart.png"], afterUsing: "Heart.png"), ["Heart.png", "Star.png"])
        let many = (0..<StickerListing.maximumRememberedNames).map { number in "Sticker \(number).png" }
        let remembered = StickerListing.rememberedNames(many, afterUsing: "New.png")
        XCTAssertEqual(remembered.count, StickerListing.maximumRememberedNames)
        XCTAssertEqual(remembered.first, "New.png")
        XCTAssertEqual(remembered.last, "Sticker \(StickerListing.maximumRememberedNames - 2).png")
    }

    func testTheDefaultFolderIsStickers() {
        XCTAssertEqual(StickerListing.defaultFolder.rawValue, "Stickers")
    }
}
