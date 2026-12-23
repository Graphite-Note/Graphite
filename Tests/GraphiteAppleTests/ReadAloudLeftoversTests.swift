/**
 * File: ReadAloudLeftoversTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The voices and the saved audio Read Aloud left on a device are deleted, and nothing beside them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore
import GraphiteTestSupport
import XCTest
@testable import GraphiteApple

final class ReadAloudLeftoversTests: XCTestCase {
    private func exists(_ location: URL) -> Bool { FileManager.default.fileExists(atPath: location.path) }

    func testTheVoicesHalfDownloadedOnesAndTheSavedAudioAreDeletedAndNothingElse() async throws {
        let device = try TemporaryVault.make(prefix: "ReadAloudLeftovers", files: [
            "Application Support/Voices/pocket/model.safetensors": "a voice",
            "Application Support/Voices/dia.partial/model.safetensors.resume": "half a voice",
            "Caches/ReadAloudAudio/passage.m4a": "a saved passage",
            "Application Support/Drawing Drafts/draft.json": "a draft",
            "Application Support/Recordings/lecture.m4a": "a recording",
            "Caches/Index/vault.sqlite": "an index"
        ], for: self)
        let voices = device.location(of: "Application Support/Voices")
        var voicesStoodWhenDownloadsWereCancelled = false

        await ReadAloudLeftovers.remove(from: .temporary(below: device.root)) { voicesStoodWhenDownloadsWereCancelled = exists(voices) }

        XCTAssertTrue(voicesStoodWhenDownloadsWereCancelled, "Downloads end first, or one could bring its folder back.")
        XCTAssertFalse(exists(voices))
        XCTAssertFalse(exists(device.location(of: "Caches/ReadAloudAudio")))
        for kept in ["Application Support/Drawing Drafts/draft.json", "Application Support/Recordings/lecture.m4a", "Caches/Index/vault.sqlite"] {
            XCTAssertTrue(exists(device.location(of: kept)), kept)
        }
    }

    func testSavedAudioAloneIsDeletedWithoutAskingForDownloads() async throws {
        let device = try TemporaryVault.make(prefix: "ReadAloudLeftovers", files: ["Caches/ReadAloudAudio/passage.m4a": "a saved passage"], for: self)
        var cancelCount = 0
        await ReadAloudLeftovers.remove(from: .temporary(below: device.root)) { cancelCount += 1 }
        XCTAssertFalse(exists(device.location(of: "Caches/ReadAloudAudio")))
        XCTAssertEqual(cancelCount, 0)
    }

    func testALaunchWithoutLeftoversChangesNothingAndMakesNoFolder() async throws {
        let device = try TemporaryVault.make(prefix: "ReadAloudLeftovers", for: self)
        var cancelCount = 0
        await ReadAloudLeftovers.remove(from: .temporary(below: device.root)) { cancelCount += 1 }
        XCTAssertEqual(cancelCount, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: device.root.path), [])
    }
}
