/**
 * File: DownloadedFileCheckMemoryTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: A downloaded file's SHA-256 is that of its bytes, and checking it keeps no part of the file in memory.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */
import XCTest
import CryptoKit
import Darwin
@testable import GraphiteApple
import GraphiteTestSupport

/// `DownloadedFileCheck` reads a file a megabyte at a time. Each part read stayed in memory until the whole file was
/// checked, so checking a 400 MB voice took 400 MB.
final class DownloadedFileCheckMemoryTests: XCTestCase {
    private static let fileSize = 48 * 1_048_576

    private func temporaryFile(holding data: Data) throws -> URL {
        try TemporaryVault.make(prefix: "DownloadedFileCheck", for: self).writeFile("file", data: data)
    }

    /// Bytes malloc holds for the process now.
    private static var bytesInUse: Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return statistics.size_in_use
    }

    func testAFileOfSeveralPartsAndAnEmptyOneMatchTheirSHA256() throws {
        for data in [Data((0..<(2 * 1_048_576 + 77)).map { index in UInt8(truncatingIfNeeded: index &* 31) }), Data()] {
            let sha256 = SHA256.hash(data: data).map { byte in String(format: "%02x", byte) }.joined()
            let location = try temporaryFile(holding: data)
            XCTAssertTrue(DownloadedFileCheck.matches(location, byteCount: Int64(data.count), sha256: sha256.uppercased()), "\(data.count) bytes")
            XCTAssertFalse(DownloadedFileCheck.matches(location, byteCount: Int64(data.count) + 1, sha256: sha256), "\(data.count) bytes")
        }
    }

    /// Checked inside a pool that has not drained yet: the parts read are already gone.
    func testCheckingALargeFileKeepsNoPartOfIt() throws {
        let location = try temporaryFile(holding: Data(count: Self.fileSize))
        var growth = 0
        autoreleasepool {
            let before = Self.bytesInUse
            XCTAssertNotNil(DownloadedFileCheck.sha256(of: location))
            growth = Self.bytesInUse - before
        }
        XCTAssertLessThan(growth, 4 * 1_048_576, "Memory in use grew by \(growth / 1_048_576) MB checking a 48 MB file")
    }
}
