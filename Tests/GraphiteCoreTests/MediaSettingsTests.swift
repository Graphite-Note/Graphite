/**
 * File: MediaSettingsTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The vault's "Keep Videos in iCloud" in `.obsidian/graphite-media.json` (#362): its default, its reading and
 *              its writing, which keeps keys this build does not know.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

final class MediaSettingsTests: XCTestCase {
    func testAVaultWithoutTheFileOrWithAnUnreadableOneDownloadsVideosAsBefore() {
        XCTAssertFalse(MediaSettings(configurationData: nil).keepsVideosInICloud, "No file: videos are downloaded as before")
        XCTAssertFalse(MediaSettings(configurationData: Data("not json".utf8)).keepsVideosInICloud, "A damaged file reads as the default")
        XCTAssertFalse(MediaSettings(configurationData: Data(#"{"keepVideosInICloud": "yes"}"#.utf8)).keepsVideosInICloud,
                       "A value of another type reads as the default")
    }

    func testTheSettingIsSavedInTheVaultAndKeepsKeysItDoesNotKnow() async throws {
        let vault = try TemporaryVault.make(files: [".obsidian/graphite-media.json": #"{"laterKey": 3}"#], for: self)
        let store = VaultStore(root: vault.root)
        try await store.saveMediaSettings(MediaSettings(keepsVideosInICloud: true))
        let readSettings = try await store.mediaSettings()
        XCTAssertTrue(readSettings.keepsVideosInICloud)
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: vault.root.appendingPathComponent(MediaSettings.configurationPath))) as? [String: Any]
        XCTAssertEqual(written?["keepVideosInICloud"] as? Bool, true)
        XCTAssertEqual(written?["laterKey"] as? Int, 3, "A key of a later build stays")
    }
}
