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
 * Version: 0.3
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
private final class OffloadedVideos {
    var names: [String] = []
}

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

    /// The download state of every note and picture was asked of iCloud to find the videos, one file after another (#544).
    func testFindingTheDownloadedVideosAsksTheCloudAboutTheVideosOnly() throws {
        let vault = try TemporaryVault.make(files: ["Clip.mp4": "", "Lectures/Part 1.MOV": "", "Lectures/In iCloud.webm": "", ".trash/Old.mp4": "",
                                                    "Note.md": "# Note", "Lectures/Slides.pdf": "", "Lectures/Picture.png": ""], for: self)
        var askedNames: [String] = []
        let downloaded = DownloadedVideos.find(in: vault.root) { location in
            askedNames.append(location.lastPathComponent)
            return location.lastPathComponent == "In iCloud.webm" ? nil : 100
        }
        XCTAssertEqual(askedNames.sorted(), ["Clip.mp4", "In iCloud.webm", "Part 1.MOV"])
        XCTAssertEqual(downloaded.locations.map(\.lastPathComponent).sorted(), ["Clip.mp4", "Part 1.MOV"])
        XCTAssertEqual(downloaded.byteCount, 200)
    }

    /// The pass ends when the app leaves the front; the walk went on to its end all the same.
    func testAWalkForVideosEndsWithTheTaskThatAskedForIt() async throws {
        let vault = try TemporaryVault.make(files: ["Clip 1.mp4": "", "Clip 2.mp4": "", "Clip 3.mp4": ""], for: self)
        let root = vault.root
        let askedCount = await Task.detached {
            var askedCount = 0
            _ = DownloadedVideos.find(in: root) { _ in
                askedCount += 1
                withUnsafeCurrentTask { task in task?.cancel() }
                return 1
            }
            return askedCount
        }.value
        XCTAssertEqual(askedCount, 1)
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

    /// A kept video renamed, or in a folder moved, was offloaded by the next pass: it was kept by its old path (HUNT-483).
    func testKeepDownloadedAndTheLastUseFollowAVideoThatMoves() async throws {
        let vault = try TemporaryVault.make(files: ["Lectures/Part 1.mp4": "", "Lectures 2/Part 1.mp4": ""], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let vaultIdentifier = UUID()
        let downloads = VideoDownloads()
        downloads.useVault(root: vault.root, identifier: vaultIdentifier, vaultSettings: MediaSettings(), defaults: deviceState.preferences)
        let inOtherFolder = vault.root.appendingPathComponent("Lectures 2/Part 1.mp4")
        await downloads.setKeptDownloaded(true, vault.root.appendingPathComponent("Lectures/Part 1.mp4"))
        await downloads.setKeptDownloaded(true, inOtherFolder)

        downloads.followMove(from: try VaultPath("Lectures"), to: try VaultPath("Archive/Lectures"))
        XCTAssertTrue(downloads.isKeptDownloaded(vault.root.appendingPathComponent("Archive/Lectures/Part 1.mp4")))
        XCTAssertFalse(downloads.isKeptDownloaded(vault.root.appendingPathComponent("Lectures/Part 1.mp4")))
        XCTAssertTrue(downloads.isKeptDownloaded(inOtherFolder), "A folder whose name only starts the same stays.")
        let records = VideoDownloadRecords(defaults: deviceState.preferences, vaultIdentifier: vaultIdentifier)
        XCTAssertEqual(Set(records.lastUseDates.keys), ["Archive/Lectures/Part 1.mp4", "Lectures 2/Part 1.mp4"])

        downloads.followMove(from: try VaultPath("Archive/Lectures/Part 1.mp4"), to: try VaultPath("Archive/Lectures/Intro.mp4"))
        XCTAssertTrue(downloads.isKeptDownloaded(vault.root.appendingPathComponent("Archive/Lectures/Intro.mp4")))
    }

    /// A pass over many videos takes minutes; one chosen with Keep Downloaded meanwhile was still offloaded (HUNT-484).
    func testAPassLeavesAVideoKeptSinceItBegan() async throws {
        let vault = try TemporaryVault.make(files: ["Clip.mp4": ""], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let downloads = VideoDownloads()
        downloads.useVault(root: vault.root, identifier: UUID(), vaultSettings: MediaSettings(), defaults: deviceState.preferences)
        let clip = vault.root.appendingPathComponent("Clip.mp4")
        XCTAssertTrue(downloads.mayBeOffloadedByAPass(clip))
        await downloads.setKeptDownloaded(true, clip)
        XCTAssertFalse(downloads.mayBeOffloadedByAPass(clip))
    }

    /// Each window makes its own passes, and knew only of the players in it.
    /// With When Its Note Closes, closing the note in one window took the file from under the other window's player.
    func testAVideoClosedInOneWindowStaysWhileAnotherPlaysIt() async throws {
        let vault = try TemporaryVault.make(files: ["Shared.mp4": "", "Alone.mp4": ""], for: self)
        let openVideos = OpenVideos()
        let closing = VideoDownloads(openVideos: openVideos), other = VideoDownloads(openVideos: openVideos)
        let offloaded = OffloadedVideos()
        closing.offloadReleasedVideo = { location in offloaded.names.append(location.lastPathComponent) }
        // The players are made and never play.
        let stillOpen = EmbeddedMediaPlayback(location: vault.root.appendingPathComponent("Shared.mp4"))
        other.register(stillOpen)
        autoreleasepool {
            // Let go in this order, so the shared video is decided on before the other.
            for name in ["Shared.mp4", "Alone.mp4"] {
                let playback = EmbeddedMediaPlayback(location: vault.root.appendingPathComponent(name))
                playback.offloadsWhenReleased = true
                closing.register(playback)
            }
        }
        try await waitUntil("the video only this window had open is offloaded") { offloaded.names.contains("Alone.mp4") }
        withExtendedLifetime(stillOpen) { XCTAssertEqual(offloaded.names, ["Alone.mp4"], "The shared one still plays in the other window.") }
    }

    func testAPassOfOneWindowLeavesAVideoOpenInAnother() throws {
        let vault = try TemporaryVault.make(files: ["Clip.mp4": ""], for: self)
        let deviceState = try IsolatedDeviceState.make(for: self)
        let vaultIdentifier = UUID()
        let openVideos = OpenVideos()
        let watching = VideoDownloads(openVideos: openVideos), other = VideoDownloads(openVideos: openVideos)
        for downloads in [watching, other] {
            downloads.useVault(root: vault.root, identifier: vaultIdentifier, vaultSettings: MediaSettings(), defaults: deviceState.preferences)
        }
        let clip = vault.root.appendingPathComponent("Clip.mp4")
        XCTAssertTrue(other.mayBeOffloadedByAPass(clip))
        // The player is made and never plays.
        let playback = EmbeddedMediaPlayback(location: clip)
        withExtendedLifetime(playback) {
            watching.register(playback)
            XCTAssertFalse(watching.mayBeOffloadedByAPass(clip))
            XCTAssertFalse(other.mayBeOffloadedByAPass(clip), "It is open in the other window.")
        }
    }
}
