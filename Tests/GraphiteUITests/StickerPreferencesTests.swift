/**
 * File: StickerPreferencesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What the device keeps about stickers: the keys, the folder typed in Settings and the last used names.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// The stored keys and values are a promise to settings already saved, as in `GraphitePreferencesPersistedKeysTests`.
@MainActor
final class StickerPreferencesTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = try IsolatedDeviceState.make(prefix: "StickerPreferences", for: self).preferences
    }

    override func tearDown() async throws { defaults = nil }

    func testNothingStoredIsTheStickersFolderAndNoNames() {
        let preferences = StickerPreferences(defaults: defaults)
        XCTAssertEqual(preferences.folder.rawValue, "Stickers")
        XCTAssertEqual(preferences.lastUsedNames, [])
        XCTAssertNil(defaults.object(forKey: "GraphiteStickerFolder"), "Reading stores nothing.")
    }

    func testTheFolderAndTheNamesAreKeptUnderTheirKeysAndReadAgain() throws {
        let preferences = GraphitePreferences(defaults: defaults).stickers
        XCTAssertTrue(preferences.chooseFolder(typed: " Assets/Stickers/ "))
        preferences.wasUsed(try VaultPath("Assets/Stickers/Star.png"))
        preferences.wasUsed(try VaultPath("Assets/Stickers/Heart.png"))
        XCTAssertEqual(defaults.string(forKey: "GraphiteStickerFolder"), "Assets/Stickers")
        XCTAssertEqual(defaults.stringArray(forKey: "GraphiteLastUsedStickers"), ["Heart.png", "Star.png"])
        let readAgain = GraphitePreferences(defaults: defaults).stickers
        XCTAssertEqual(readAgain.folder.rawValue, "Assets/Stickers")
        XCTAssertEqual(readAgain.lastUsedNames, ["Heart.png", "Star.png"])
    }

    func testTheVaultFolderItselfIsKeptAsASlash() {
        let preferences = StickerPreferences(defaults: defaults)
        XCTAssertTrue(preferences.chooseFolder(typed: "/"))
        XCTAssertEqual(preferences.folder, .root)
        XCTAssertEqual(preferences.shownFolder, "/")
        XCTAssertEqual(StickerPreferences(defaults: defaults).folder, .root)
    }

    func testABlankFolderGoesBackToStickersAndOneOutsideTheVaultIsRefused() {
        let preferences = StickerPreferences(defaults: defaults)
        XCTAssertTrue(preferences.chooseFolder(typed: "Assets"))
        XCTAssertFalse(preferences.chooseFolder(typed: "../Elsewhere"))
        XCTAssertEqual(preferences.folder.rawValue, "Assets", "A refused folder leaves the one there was.")
        XCTAssertTrue(preferences.chooseFolder(typed: "  "))
        XCTAssertEqual(preferences.folder, StickerListing.defaultFolder)
    }

    /// The page keeps the typed text, however its rows come and go as it scrolls.
    func testAFolderTypedInSettingsIsSavedOnceAndOnlyWhenItWasTyped() throws {
        let preferences = StickerPreferences(defaults: defaults)
        var typedFolder = TypedStickerFolder()
        typedFolder.show(preferences)
        XCTAssertEqual(typedFolder.text, "Stickers")
        XCTAssertNil(typedFolder.save(to: preferences))
        XCTAssertNil(defaults.object(forKey: "GraphiteStickerFolder"), "Nothing typed, nothing stored.")

        typedFolder.text = "Assets/"
        XCTAssertNil(typedFolder.save(to: preferences))
        XCTAssertEqual(preferences.folder.rawValue, "Assets")
        XCTAssertEqual(typedFolder.text, preferences.shownFolder)

        typedFolder.text = "../Elsewhere"
        let refusal = try XCTUnwrap(typedFolder.save(to: preferences))
        XCTAssertTrue(refusal.contains("../Elsewhere") && refusal.contains("Assets"), refusal)
        XCTAssertEqual(typedFolder.text, preferences.shownFolder, "The field shows the folder still in use.")
        XCTAssertNil(typedFolder.save(to: preferences), "It is told once.")
    }

    /// Another window's Settings chose a folder: closing this page does not put the old one back.
    func testAFolderNotTypedHereIsLeftAsAnotherWindowChoseIt() {
        let preferences = StickerPreferences(defaults: defaults)
        var typedFolder = TypedStickerFolder()
        typedFolder.show(preferences)
        XCTAssertTrue(preferences.chooseFolder(typed: "Assets"))
        XCTAssertNil(typedFolder.save(to: preferences))
        XCTAssertEqual(preferences.folder.rawValue, "Assets")
        typedFolder.follow(preferences)
        XCTAssertEqual(typedFolder.text, "Assets")

        typedFolder.text = "Pictu"
        XCTAssertTrue(preferences.chooseFolder(typed: "Media"))
        typedFolder.follow(preferences)
        XCTAssertEqual(typedFolder.text, "Pictu", "A name still being typed stays.")
    }

    func testAStoredFolderThatIsNoPathReadsAsStickers() {
        defaults.set("../Elsewhere", forKey: "GraphiteStickerFolder")
        XCTAssertEqual(StickerPreferences(defaults: defaults).folder, StickerListing.defaultFolder)
    }
}
