/**
 * File: LibraryPreviewLoaderHostedTests.swift
 * -------------------------------------------
 * Layer: Tests
 * Description: The library's tiles of a vault in Graphite's own folder on the iPhone and the iPad ask no file provider.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
@testable import GraphiteApple

final class LibraryPreviewLoaderHostedTests: XCTestCase {
    func testAVaultInGraphitesOwnFolderIsNotAskedAbout() {
        let note = URL.documentsDirectory.appendingPathComponent("Vault/Lecture.md")
        XCTAssertTrue(LibraryPreviewLoader.isOnThisDevice(note, askingProvider: { _ in XCTFail("Every file there is on the device."); return false }))
        let noteInCloud = URL(fileURLWithPath: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Vault/Lecture.md")
        XCTAssertFalse(LibraryPreviewLoader.isOnThisDevice(noteInCloud, askingProvider: { _ in false }), "One in iCloud Drive is.")
    }
}
#endif
