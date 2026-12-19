/**
 * File: FileRevisionReadTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A file's revision read from the file a megabyte at a time is the revision of its bytes, and reading it
 *              keeps no part of it in memory once the read returns.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
import XCTest
import Darwin
@testable import GraphiteCore
import GraphiteTestSupport

/// `FileRevision.read` hashes a file a megabyte at a time. Each part read was autoreleased and stayed in memory until the
/// caller's autorelease pool drained: opening a 97 MB PDF held 97 MB more at its peak (Docs/Memory-and-speed-iPad-todo.md).
final class FileRevisionReadTests: XCTestCase {
    private func temporaryFile(holding data: Data) throws -> URL {
        try TemporaryVault.make(prefix: "FileRevisionRead", for: self).writeFile("file", data: data)
    }

    private static func bytes(count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    /// Bytes malloc holds for the process now.
    private static var bytesInUse: Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return statistics.size_in_use
    }

    func testAFileOfSeveralPartsHasTheRevisionOfItsBytes() throws {
        let data = Self.bytes(count: 3 * 1_048_576 + 12_345)
        let location = try temporaryFile(holding: data)
        XCTAssertEqual(try FileRevision.read(location), FileRevision.of(data))
        XCTAssertEqual(try FileRevision.read(location).size, UInt64(data.count))
    }

    func testFilesOfExactlyOnePartAndOfNoBytesHaveTheRevisionOfTheirBytes() throws {
        for data in [Self.bytes(count: 1_048_576), Data()] {
            XCTAssertEqual(try FileRevision.read(try temporaryFile(holding: data)), FileRevision.of(data), "\(data.count) bytes")
        }
    }

    /// Read inside a pool that has not drained yet, as an opening PDF's revision is: the parts read are already gone.
    func testReadingALargeFileKeepsNoPartOfItOnceTheReadReturns() throws {
        let fileSize = 48 * 1_048_576
        let location = try temporaryFile(holding: Data(count: fileSize))
        var growth = 0
        try autoreleasepool {
            let before = Self.bytesInUse
            let revision = try FileRevision.read(location)
            growth = Self.bytesInUse - before
            XCTAssertEqual(revision.size, UInt64(fileSize))
        }
        XCTAssertLessThan(growth, 4 * 1_048_576, "Memory in use grew by \(growth / 1_048_576) MB reading a 48 MB file")
    }
}
