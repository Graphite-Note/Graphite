/**
 * File: StickerPreferencesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What the device keeps about stickers: the keys, the folder typed in Settings and the last used names.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 30/12/2026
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
        XCTAssertEqual(preferences.shownFolder(inVault: nil), "/")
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
        XCTAssertEqual(typedFolder.text, preferences.shownFolder(inVault: nil))

        typedFolder.text = "../Elsewhere"
        let refusal = try XCTUnwrap(typedFolder.save(to: preferences))
        XCTAssertTrue(refusal.contains("../Elsewhere") && refusal.contains("Assets"), refusal)
        XCTAssertEqual(typedFolder.text, preferences.shownFolder(inVault: nil), "The field shows the folder still in use.")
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

    /// The setting is one for every vault, and another vault can have a folder of the old name.
    func testAFolderRenamedInOneVaultIsFollowedThereOnly() throws {
        let preferences = StickerPreferences(defaults: defaults)
        let vault = UUID(), otherVault = UUID()
        XCTAssertTrue(preferences.chooseFolder(typed: "Assets/Stickers", inVault: vault))
        preferences.followMove(from: try VaultPath("Assets"), to: try VaultPath("Media"), inVault: vault)
        preferences.followMove(from: try VaultPath("Notes"), to: try VaultPath("Archive"), inVault: otherVault)
        let readAgain = StickerPreferences(defaults: defaults)
        XCTAssertEqual(readAgain.folder(inVault: vault).rawValue, "Media/Stickers")
        XCTAssertEqual(readAgain.folder(inVault: otherVault).rawValue, "Assets/Stickers")
        XCTAssertEqual(readAgain.folder(inVault: nil).rawValue, "Assets/Stickers")

        // Settings show the folder of the vault in front, and closing them changes nothing.
        var typedFolder = TypedStickerFolder()
        typedFolder.show(readAgain, inVault: vault)
        XCTAssertEqual(typedFolder.text, "Media/Stickers")
        XCTAssertNil(typedFolder.save(to: readAgain, inVault: vault))
        XCTAssertEqual(readAgain.folder(inVault: vault).rawValue, "Media/Stickers")

        // The old name again is taken for this vault, and another one for all.
        XCTAssertTrue(readAgain.chooseFolder(typed: "Assets/Stickers", inVault: vault))
        XCTAssertEqual(readAgain.folder(inVault: vault).rawValue, "Assets/Stickers")
        readAgain.followMove(from: try VaultPath("Assets/Stickers"), to: try VaultPath("Icons"), inVault: otherVault)
        XCTAssertTrue(readAgain.chooseFolder(typed: "Pictures", inVault: vault))
        XCTAssertEqual(readAgain.folder(inVault: otherVault).rawValue, "Pictures")
        XCTAssertEqual(StickerPreferences(defaults: defaults).folder(inVault: otherVault).rawValue, "Pictures")
    }

    /// A disk takes "assets" for "Assets", so the setting works typed so, and stopped working once the folder was renamed.
    func testAFolderTypedInOtherCapitalsFollowsItsMove() throws {
        let preferences = StickerPreferences(defaults: defaults)
        let vault = UUID()
        XCTAssertTrue(preferences.chooseFolder(typed: "assets/Stickers", inVault: vault))
        preferences.followMove(from: try VaultPath("Assets"), to: try VaultPath("Media"), inVault: vault)
        XCTAssertEqual(preferences.folder(inVault: vault).rawValue, "Media/Stickers")
        preferences.followMove(from: try VaultPath("MEDIA/stickers"), to: try VaultPath("Icons"), inVault: vault)
        XCTAssertEqual(preferences.folder(inVault: vault).rawValue, "Icons")
        preferences.followMove(from: try VaultPath("Icon"), to: try VaultPath("Elsewhere"), inVault: vault)
        XCTAssertEqual(preferences.folder(inVault: vault).rawValue, "Icons")
    }

    /// The folder typed is still there after the move of the other, as on a disk that tells capitals apart.
    func testAFolderStillThereDoesNotFollowAnotherOfItsName() async throws {
        let device = try IsolatedWorkspaceDevice.make(for: self)
        let workspace = device.makeWorkspace()
        let vault = try TemporaryVault.make(prefix: "StickerCapitals", files: ["Assets/Stickers/Star.md": ""], for: self)
        try await workspace.openFolderAsVault(vault.root)
        let vaultIdentifier = try XCTUnwrap(workspace.currentVaultIdentifier)
        XCTAssertTrue(workspace.preferences.stickers.chooseFolder(typed: "assets/Stickers", inVault: vaultIdentifier))
        workspace.followMoveInSettings(from: try VaultPath("Assets"), to: try VaultPath("Media"))
        XCTAssertEqual(workspace.preferences.stickers.folder(inVault: vaultIdentifier).rawValue, "assets/Stickers")
        // A rename asked for before the vault has been read is refused, as its links are not known yet.
        try await waitUntil("the vault has been read") { workspace.indexScan.hasFinished }
        await workspace.rename(try VaultPath("Assets"), to: "Media")
        XCTAssertEqual(workspace.preferences.stickers.folder(inVault: vaultIdentifier).rawValue, "Media/Stickers")
    }

    func testAStoredFolderThatIsNoPathReadsAsStickers() {
        defaults.set("../Elsewhere", forKey: "GraphiteStickerFolder")
        XCTAssertEqual(StickerPreferences(defaults: defaults).folder, StickerListing.defaultFolder)
    }
}
