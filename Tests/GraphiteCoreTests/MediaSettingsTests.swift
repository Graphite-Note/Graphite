/**
 * File: MediaSettingsTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The vault setting of 7 December 2026, "Keep Videos in iCloud" in `.obsidian/graphite-media.json` (#362),
 *              read to carry it over to the device: its default and its reading.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 08/12/2026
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

    func testTheVaultsFileIsReadAsItWasWritten() async throws {
        let vault = try TemporaryVault.make(files: [".obsidian/graphite-media.json": #"{"keepVideosInICloud": true, "laterKey": 3}"#], for: self)
        let readSettings = try await VaultStore(root: vault.root).mediaSettings()
        XCTAssertTrue(readSettings.keepsVideosInICloud)
    }
}
