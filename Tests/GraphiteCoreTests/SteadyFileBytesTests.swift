/**
 * File: SteadyFileBytesTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Bytes read from a file another program then shortens, empties or replaces stay as they were read.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class SteadyFileBytesTests: XCTestCase {
    private var vault: TemporaryVault!

    override func setUpWithError() throws {
        vault = try TemporaryVault.make(prefix: "SteadyFileBytes", for: self)
        try FileManager.default.createDirectory(at: clones, withIntermediateDirectories: true)
    }

    private var clones: URL { vault.location(of: "Clones") }

    private func file(named name: String, byteCount: Int) throws -> (location: URL, bytes: Data) {
        let bytes = Data((0..<byteCount).map { index in UInt8(truncatingIfNeeded: index &* 31 &+ index >> 8) })
        let location = vault.location(of: name)
        try bytes.write(to: location)
        return (location, bytes)
    }

    /// Fails by ending the test process (`SIGBUS`) when the bytes are the file itself.
    func testALargeFileShortenedInPlaceKeepsTheBytesRead() throws {
        let (location, bytes) = try file(named: "Slides.pdf", byteCount: 2_000_000)
        let read = try SteadyFileBytes.read(location, cloningInto: clones)
        let otherProgram = try FileHandle(forWritingTo: location)
        try otherProgram.truncate(atOffset: 0)
        try otherProgram.write(contentsOf: Data("%PDF".utf8))
        try otherProgram.close()
        XCTAssertEqual(read, bytes)
        XCTAssertEqual(try SteadyFileBytes.read(location), Data("%PDF".utf8), "The next reading has the new file.")
    }

    func testNothingIsLeftInTheTemporaryFolder() throws {
        let (location, bytes) = try file(named: "Slides.pdf", byteCount: 2_000_000)
        let read = try SteadyFileBytes.read(location, cloningInto: clones)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: clones.path), [])
        XCTAssertEqual(read, bytes)
    }

    func testASmallFileAndAnEmptyOneAreRead() throws {
        let (note, noteBytes) = try file(named: "Dogs.md", byteCount: 900)
        let (empty, _) = try file(named: "Empty.md", byteCount: 0)
        XCTAssertEqual(try SteadyFileBytes.read(note), noteBytes)
        XCTAssertEqual(try SteadyFileBytes.read(empty), Data())
    }

    func testAFileThatCannotBeClonedIsStillRead() throws {
        let (location, bytes) = try file(named: "Slides.pdf", byteCount: 600_000)
        XCTAssertEqual(try SteadyFileBytes.read(location, cloningInto: vault.location(of: "Not there")), bytes)
    }

    func testAMissingFileIsAnError() {
        XCTAssertThrowsError(try SteadyFileBytes.read(vault.location(of: "Gone.pdf")))
    }
}
