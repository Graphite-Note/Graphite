/**
 * File: VaultIndexScanProgressTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: A scan of the whole vault tells how far it has come: per chunk of files and not per file, with the count the
 *              index held before as its expectation, and never for a scan of one folder.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import XCTest
import Synchronization
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class VaultIndexScanProgressTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "ScanProgressVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
        for number in 0..<600 { try Data("note \(number)".utf8).write(to: vault.appendingPathComponent("Note \(number).md")) }
    }

    private func collectingProgress(expectedFileCount: Int? = nil, folder: VaultPath? = nil) async throws -> [IndexingProgress] {
        let told = Mutex<[IndexingProgress]>([])
        let request = ScanProgressRequest(expectedFileCount: expectedFileCount, interval: .zero) { progress in told.withLock { $0.append(progress) } }
        _ = try await index.reconcile(root: vault, inside: folder, progress: request)
        return told.withLock { $0 }
    }

    func testAScanTellsItsProgressOncePerChunkOfFilesAndNotOncePerFile() async throws {
        let told = try await collectingProgress(expectedFileCount: 600)
        XCTAssertEqual(told.map(\.examinedFiles), [256, 512], "One report for each full chunk of 256 files, in order.")
        XCTAssertTrue(told.allSatisfy { $0.expectedFiles == 600 })
    }

    func testAVaultTheIndexHasNeverSeenHasNoExpectedSize() async throws {
        let told = try await collectingProgress()
        XCTAssertFalse(told.isEmpty)
        XCTAssertTrue(told.allSatisfy { $0.expectedFiles == nil })
    }

    func testTheExpectedSizeIsWhatTheIndexHeldBeforeTheScan() async throws {
        _ = try await index.reconcile(root: vault)
        try Data("more".utf8).write(to: vault.appendingPathComponent("Added.md"))
        let told = try await collectingProgress()
        XCTAssertTrue(told.allSatisfy { $0.expectedFiles == 600 })
    }

    func testAScanThatEndsWithinTheFirstIntervalTellsNothing() async throws {
        let told = Mutex<[IndexingProgress]>([])
        let request = ScanProgressRequest(expectedFileCount: nil, interval: .seconds(3600)) { progress in told.withLock { $0.append(progress) } }
        _ = try await index.reconcile(root: vault, progress: request)
        XCTAssertTrue(told.withLock { $0 }.isEmpty, "A number that flashes by says nothing.")
    }

    func testAScanOfOneFolderTellsNothing() async throws {
        try FileManager.default.createDirectory(at: vault.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        for number in 0..<300 { try Data("n".utf8).write(to: vault.appendingPathComponent("Folder/F\(number).md")) }
        let told = try await collectingProgress(folder: try VaultPath("Folder"))
        XCTAssertTrue(told.isEmpty)
    }
}
