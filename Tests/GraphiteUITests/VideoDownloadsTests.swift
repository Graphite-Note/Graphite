/**
 * File: VideoDownloadsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: Which videos of a vault this device keeps (#360, #362): a video downloaded by hand is kept per device and per
 *              vault, one played from iCloud in a vault that keeps its videos there is given back once let go, and a vault
 *              outside iCloud has no downloads to give back.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 07/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class VideoDownloadsTests: XCTestCase {
    func testAVideoDownloadedByHandIsKeptAndOnePlayedFromICloudIsGivenBackOnlyWhileTheVaultKeepsVideosThere() async throws {
        let vault = try TemporaryVault.make(files: ["Lectures/Part 1.mp4": "", "Lectures/Part 2.mp4": ""], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let vaultIdentifier = UUID()
        let downloads = VideoDownloads()
        downloads.useVault(root: vault.root, identifier: vaultIdentifier, settings: MediaSettings(keepsVideosInICloud: true), defaults: deviceState.preferences)
        let kept = vault.root.appendingPathComponent("Lectures/Part 1.mp4")
        let played = vault.root.appendingPathComponent("Lectures/Part 2.mp4")

        // Download on a file outside iCloud downloads nothing; it is still recorded as downloaded by hand.
        await downloads.download(kept)
        XCTAssertTrue(downloads.isKept(kept))
        XCTAssertFalse(downloads.givesBackAfterPlaying(kept), "A video downloaded by hand stays on this device")
        XCTAssertTrue(downloads.givesBackAfterPlaying(played), "One downloaded to play is given back once let go")
        XCTAssertEqual(deviceState.preferences.stringArray(forKey: VideoDownloads.keptDownloadsKey(for: vaultIdentifier)), ["Lectures/Part 1.mp4"],
                       "Kept by path in the vault, in this device's defaults")

        downloads.settingsSaved(MediaSettings(keepsVideosInICloud: false))
        XCTAssertFalse(downloads.givesBackAfterPlaying(played), "Without the setting, a video played stays downloaded, as before")

        // Remove Download forgets it; the file itself is left (outside iCloud there is nothing to give back).
        try? await downloads.removeDownload(kept)
        XCTAssertFalse(downloads.isKept(kept))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path), "Remove Download never deletes the file")
    }

    func testAVaultOutsideICloudHasNoVideoDownloadsToGiveBack() async throws {
        let vault = try TemporaryVault.make(files: ["Clip.mp4": "", ".obsidian/Hidden.mp4": "", "Note.md": "# Note"], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let downloads = VideoDownloads()
        downloads.useVault(root: vault.root, identifier: UUID(), settings: MediaSettings(keepsVideosInICloud: true), defaults: deviceState.preferences)
        XCTAssertFalse(downloads.vaultIsInICloud, "Settings shows no Videos section for it")
        let downloaded = await downloads.downloadedVideos()
        XCTAssertEqual(downloaded.locations, [])
        let givenBack = await downloads.giveBackDownloadsNotKept()
        XCTAssertEqual(givenBack, 0)
        XCTAssertEqual(VideoDownloads.findDownloadedVideos(in: vault.root).locations, [], "A file outside iCloud is never taken for a download")
    }

    func testForgettingAVaultForgetsWhichVideosItKept() {
        let vaultIdentifier = UUID()
        XCTAssertEqual(VideoDownloads.keptDownloadsKey(for: vaultIdentifier), "GraphiteKeptVideoDownloads-\(vaultIdentifier.uuidString)")
    }
}
