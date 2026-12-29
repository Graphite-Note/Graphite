/**
 * File: PickedVideoFileTests.swift
 * --------------------------------
 * Layer: Test
 * Description: A video picked from the photo library is kept as a file of its own after the system has removed the
 *              file it offered, and then gets the name the vault keeps it under.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import GraphiteTestSupport
import XCTest
@testable import GraphiteUI

final class PickedVideoFileTests: XCTestCase {
    func testKeepsACopyNamedForTheVaultAfterTheOfferedFileIsGone() throws {
        let vault = try TemporaryVault.make(prefix: "PickedVideo", for: self)
        let bytes = Data("video".utf8)
        let offered = try vault.writeFile("Offered.MOV", data: bytes)

        let video = try PickedVideoFile(copying: offered)
        addTeardownBlock { try? FileManager.default.removeItem(at: video.location.deletingLastPathComponent()) }
        try FileManager.default.removeItem(at: offered)

        let named = try video.named(at: Date(timeIntervalSince1970: 0))

        XCTAssertTrue(named.lastPathComponent.hasPrefix("Video 19"), named.lastPathComponent)
        XCTAssertEqual(named.pathExtension, "mov")
        XCTAssertEqual(try Data(contentsOf: named), bytes)
    }
}
