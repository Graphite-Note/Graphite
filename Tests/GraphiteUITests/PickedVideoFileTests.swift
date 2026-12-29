/**
 * File: PickedVideoFileTests.swift
 * --------------------------------
 * Layer: Test
 * Description: A video picked from the photo library is kept as a file of its own, under the name the vault gets,
 *              after the system has removed the file it offered.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
@testable import GraphiteUI

final class PickedVideoFileTests: XCTestCase {
    func testKeepsACopyNamedForTheVaultAfterTheOfferedFileIsGone() throws {
        let offered = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).MOV")
        let bytes = Data("video".utf8)
        try bytes.write(to: offered)
        addTeardownBlock { try? FileManager.default.removeItem(at: offered) }

        let video = try PickedVideoFile(copying: offered, at: Date(timeIntervalSince1970: 0))
        addTeardownBlock { try? FileManager.default.removeItem(at: video.location.deletingLastPathComponent()) }
        try FileManager.default.removeItem(at: offered)

        XCTAssertTrue(video.location.lastPathComponent.hasPrefix("Video 19"), video.location.lastPathComponent)
        XCTAssertEqual(video.location.pathExtension, "mov")
        XCTAssertEqual(try Data(contentsOf: video.location), bytes)
    }
}
