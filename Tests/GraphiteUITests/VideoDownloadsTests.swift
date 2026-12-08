/**
 * File: VideoDownloadsTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: What this device keeps about a vault's videos (#360, #362): Offload Watched Videos is the device's, carried
 *              over once from the vault setting of 7 December; Keep Downloaded is chosen by hand and kept per vault in the
 *              device's defaults; a vault kept only on this device has nothing to offload; and a video in a cloud that
 *              AVFoundation cannot read is downloaded to play, not called unplayable.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 08/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class VideoDownloadsTests: XCTestCase {
    func testTheOffloadDelayIsTheDevicesAndIsCarriedOverOnceFromAVaultThatKeptItsVideosInICloud() async throws {
        let vault = try TemporaryVault.make(files: ["Clip.mp4": ""], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let downloads = VideoDownloads()
        downloads.useVault(root: vault.root, identifier: UUID(), vaultSettings: MediaSettings(), defaults: deviceState.preferences)
        XCTAssertEqual(downloads.offloadDelay, .never, "Nothing chosen and nothing to carry over")
        XCTAssertNil(VideoDownloadRecords.chosenOffloadDelay(in: deviceState.preferences))

        downloads.useVault(root: vault.root, identifier: UUID(), vaultSettings: MediaSettings(keepsVideosInICloud: true), defaults: deviceState.preferences)
        XCTAssertEqual(downloads.offloadDelay, .whenNoteCloses, "The vault's Keep Videos in iCloud becomes the device's When Its Note Closes")

        await downloads.setOffloadDelay(.afterOneDay)
        let otherVault = VideoDownloads()
        otherVault.useVault(root: vault.root, identifier: UUID(), vaultSettings: MediaSettings(keepsVideosInICloud: true), defaults: deviceState.preferences)
        XCTAssertEqual(otherVault.offloadDelay, .afterOneDay, "Chosen on the device, for every vault: a vault's file no longer changes it")
        XCTAssertEqual(deviceState.preferences.string(forKey: VideoDownloadRecords.offloadDelayKey), "afterOneDay")
    }

    func testKeepDownloadedIsChosenByHandAndOffloadingByHandLetsItGo() async throws {
        let vault = try TemporaryVault.make(files: ["Lectures/Part 1.mp4": "", "Lectures/Part 2.mp4": ""], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let vaultIdentifier = UUID()
        let downloads = VideoDownloads()
        downloads.useVault(root: vault.root, identifier: vaultIdentifier, vaultSettings: MediaSettings(keepsVideosInICloud: true), defaults: deviceState.preferences)
        let kept = vault.root.appendingPathComponent("Lectures/Part 1.mp4")
        let downloaded = vault.root.appendingPathComponent("Lectures/Part 2.mp4")

        await downloads.download(downloaded)
        XCTAssertFalse(downloads.isKeptDownloaded(downloaded), "Download alone keeps nothing: the delay offloads it later")
        XCTAssertTrue(downloads.offloadsWhenReleased(downloaded))
        let records = VideoDownloadRecords(defaults: deviceState.preferences, vaultIdentifier: vaultIdentifier)
        XCTAssertNotNil(records.lastUseDates["Lectures/Part 2.mp4"], "The delay counts from the download")

        await downloads.setKeptDownloaded(true, kept)
        XCTAssertTrue(downloads.isKeptDownloaded(kept))
        XCTAssertFalse(downloads.offloadsWhenReleased(kept), "A kept video stays when its note closes")
        XCTAssertEqual(deviceState.preferences.stringArray(forKey: VideoDownloadRecords.keptDownloadsKey(for: vaultIdentifier)), ["Lectures/Part 1.mp4"],
                       "Kept by path in the vault, in this device's defaults")

        // Offload by hand lets go of Keep Downloaded; the file itself is left (outside a cloud there is nothing to offload).
        try? await downloads.offload(kept)
        XCTAssertFalse(downloads.isKeptDownloaded(kept))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path), "Offload never deletes the file")
    }

    func testAVaultKeptOnlyOnThisDeviceHasNothingToOffload() async throws {
        let vault = try TemporaryVault.make(files: ["Clip.mp4": "", ".obsidian/Hidden.mp4": "", "Note.md": "# Note"], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let downloads = VideoDownloads()
        downloads.useVault(root: vault.root, identifier: UUID(), vaultSettings: MediaSettings(), defaults: deviceState.preferences)
        await downloads.setOffloadDelay(.whenNoteCloses)
        XCTAssertFalse(downloads.vaultIsInCloud, "Settings shows no videos section for it")
        let downloaded = await downloads.downloadedVideos()
        XCTAssertEqual(downloaded, .none)
        let offloadedByDelay = await downloads.offloadDueVideos()
        XCTAssertEqual(offloadedByDelay, 0)
        let offloadedByHand = await downloads.offloadAll(includingKept: true)
        XCTAssertEqual(offloadedByHand, 0)
        XCTAssertEqual(DownloadedVideos.find(in: vault.root).locations, [], "A file outside a cloud is never taken for a download")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.root.appendingPathComponent("Clip.mp4").path))
    }

    func testAVideoInACloudThatCannotBeReadIsDownloadedToPlayRatherThanCalledUnplayable() {
        XCTAssertEqual(EmbeddedVideoPoster.availability(isPlayable: false, isInCloud: true, fileExtension: "MP4", wasJustDownloaded: false), .inCloud,
                       "An MP4 partly synced or being offloaded is downloaded first (the iPad's 2-video-full.mp4)")
        XCTAssertEqual(EmbeddedVideoPoster.availability(isPlayable: false, isInCloud: true, fileExtension: "mp4", wasJustDownloaded: true), .unplayable,
                       "Still unreadable once downloaded: it cannot be played")
        XCTAssertEqual(EmbeddedVideoPoster.availability(isPlayable: false, isInCloud: false, fileExtension: "mp4", wasJustDownloaded: false), .unplayable,
                       "A file on this device only has nothing to download")
        XCTAssertEqual(EmbeddedVideoPoster.availability(isPlayable: false, isInCloud: true, fileExtension: "webm", wasJustDownloaded: false), .unplayable,
                       "A format the system never plays is not downloaded for nothing")
        XCTAssertEqual(EmbeddedVideoPoster.availability(isPlayable: true, isInCloud: true, fileExtension: "mov", wasJustDownloaded: false), .playable)
    }

    func testAVaultForgottenForgetsItsKeptVideosAndDates() {
        let vaultIdentifier = UUID()
        XCTAssertEqual(VideoDownloadRecords.keptDownloadsKey(for: vaultIdentifier), "GraphiteKeptVideoDownloads-\(vaultIdentifier.uuidString)",
                       "The key of 7 December, so videos kept by Download then stay kept")
        XCTAssertEqual(VideoDownloadRecords.lastUseDatesKey(for: vaultIdentifier), "GraphiteVideoLastUseDates-\(vaultIdentifier.uuidString)")
    }
}
