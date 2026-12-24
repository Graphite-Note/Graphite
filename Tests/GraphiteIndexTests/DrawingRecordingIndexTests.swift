/**
 * File: DrawingRecordingIndexTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The index knows which drawings were written during a recording, so a moved recording finds them, and reads a picture for it only when it changed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
import Synchronization
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteIndex

final class DrawingRecordingIndexTests: XCTestCase {
    /// The reader of drawings the app gives the index, made up: the text of the file is the address of its recording.
    private static let reader = DrawingRecordingReader { location in
        guard let address = try? String(contentsOf: location, encoding: .utf8), address.hasPrefix("obsidian:") else { return [] } // Any other picture.
        return [InkRecording(address: address, start: 700_000_000, lengthSeconds: 60)]
    }

    private static let address = "obsidian://open?vault=Studies&file=Lecture.m4a"

    private func makeVault() throws -> URL {
        let vault = try TemporaryVault.make(prefix: "DrawingRecordingIndex", for: self).root
        for (name, text) in ["Sketch.png": Self.address, "Photo.png": "a photo", "Icon.svg": "<svg/>", "Lecture.m4a": "no sound", "Note.md": "![[Sketch.png]]"] {
            try Data(text.utf8).write(to: vault.appendingPathComponent(name))
        }
        return vault
    }

    private func makeIndex(of vault: URL, drawingRecordings: DrawingRecordingReader = reader, cloudFileStatus: CloudFileStatus = .live) throws -> VaultIndex {
        try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"), cloudFileStatus: cloudFileStatus,
                       drawingRecordings: drawingRecordings)
    }

    func testAScanFindsTheDrawingWrittenDuringARecording() async throws {
        let vault = try makeVault(), index = try makeIndex(of: vault)
        let report = try await index.reconcile(root: vault)
        XCTAssertEqual(report.failedPaths, [])
        let linking = try await index.linkingNotes(toAnyOf: [VaultPath("Lecture.m4a")])
        XCTAssertEqual(linking, [try VaultPath("Sketch.png")])
        let found = try await index.search("content:obsidian")
        XCTAssertEqual(found.results.map(\.path), [], "A drawing is found by its name, as any picture is.")
    }

    func testARefreshFollowsARecordingNamedAndOneNoLongerNamed() async throws {
        let vault = try makeVault(), index = try makeIndex(of: vault), photo = try VaultPath("Photo.png"), sketch = try VaultPath("Sketch.png")
        _ = try await index.reconcile(root: vault)
        try Data(Self.address.utf8).write(to: vault.appendingPathComponent("Photo.png"))
        try Data("a photo".utf8).write(to: vault.appendingPathComponent("Sketch.png"))
        try await index.refresh(paths: [photo, sketch], root: vault)
        let linking = try await index.linkingNotes(toAnyOf: [VaultPath("Lecture.m4a")])
        XCTAssertEqual(linking, [photo])
    }

    func testAPictureIsReadOnceAndAgainOnlyWhenItChanged() async throws {
        let readNames = Mutex<[String]>([])
        let vault = try makeVault()
        let index = try makeIndex(of: vault, drawingRecordings: DrawingRecordingReader { location in
            readNames.withLock { names in names.append(location.lastPathComponent) }
            return []
        })
        for _ in 0..<3 { _ = try await index.reconcile(root: vault) }
        XCTAssertEqual(readNames.withLock { names in names.sorted() }, ["Icon.svg", "Photo.png", "Sketch.png"])
        try Data("another photo".utf8).write(to: vault.appendingPathComponent("Photo.png"))
        _ = try await index.reconcile(root: vault)
        XCTAssertEqual(readNames.withLock { names in names.filter { name in name == "Photo.png" }.count }, 2)
        XCTAssertEqual(readNames.withLock { names in names.count }, 4)
    }

    func testAPictureInTheCloudIsNotAskedFor() async throws {
        let vault = try makeVault()
        let status = CloudFileStatus(isNotDownloaded: { location in location.pathExtension == "png" }, isDatalessPlaceholder: { location in location.pathExtension == "png" },
                                     requestDownload: { location in XCTFail("\(location.lastPathComponent) was asked for.") })
        let index = try makeIndex(of: vault, cloudFileStatus: status)
        _ = try await index.reconcile(root: vault)
        let linking = try await index.linkingNotes(toAnyOf: [VaultPath("Lecture.m4a")])
        XCTAssertEqual(linking, [])
        let named = try await index.search("Sketch")
        XCTAssertTrue(named.results.contains { result in result.path.rawValue == "Sketch.png" })
    }

    func testAnIndexWithoutAReaderKeepsDrawingsAsAnyPicture() async throws {
        let vault = try makeVault(), index = try makeIndex(of: vault, drawingRecordings: .none)
        _ = try await index.reconcile(root: vault)
        let linking = try await index.linkingNotes(toAnyOf: [VaultPath("Lecture.m4a")])
        XCTAssertEqual(linking, [])
    }
}
