/**
 * File: VaultStoreReadingTogetherTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Reading several files under one file coordination, as a rename's plan reads the notes linking to what
 *              moves: each file read or refused as a read of it alone would be, in the order asked.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 14/12/2026
 */

import XCTest
@testable import GraphiteCore
import GraphiteTestSupport

/// `VaultStore.readTogether` and `AtomicFileWriter.readTogether`.
final class VaultStoreReadingTogetherTests: XCTestCase {
    func testEachFileIsReadOrRefusedAsAloneInTheOrderAsked() async throws {
        let vault = try TemporaryVault.make(files: ["First.md": "first", "Folder/Second.md": "second", "Large.md": String(repeating: "x", count: 64)],
                                            for: self).root
        let outside = try TemporaryVault.make(prefix: "Outside", files: ["Note.md": "outside"], for: self).root
        try FileManager.default.createSymbolicLink(at: vault.appendingPathComponent("Away"), withDestinationURL: outside)
        let store = VaultStore(root: vault)
        let paths = try ["First.md", "Missing.md", "Folder/Second.md", "Large.md", "Away/Note.md"].map { path in try VaultPath(path) }

        let readings = await store.readTogether(paths, maximumBytes: 32)

        XCTAssertEqual(readings.count, 5)
        let firstAlone = try await store.read(paths[0])
        XCTAssertEqual(try readings[0].get().data, firstAlone.data)
        XCTAssertEqual(try readings[0].get().revision, firstAlone.revision)
        XCTAssertThrowsError(try readings[1].get()) { error in
            XCTAssertTrue([CocoaError.fileReadNoSuchFile, .fileNoSuchFile].contains((error as? CocoaError)?.code), "\(error)")
        }
        XCTAssertEqual(String(decoding: try readings[2].get().data, as: UTF8.self), "second")
        XCTAssertThrowsError(try readings[3].get()) { error in
            guard case .oversized? = error as? GraphiteError else { return XCTFail("\(error)") }
        }
        XCTAssertThrowsError(try readings[4].get()) { error in XCTAssertEqual(error as? GraphiteError, .outsideVault) }
    }

    func testNothingToReadReadsNothing() async throws {
        let readings = await VaultStore(root: try TemporaryVault.make(for: self).root).readTogether([])
        XCTAssertTrue(readings.isEmpty)
    }
}
