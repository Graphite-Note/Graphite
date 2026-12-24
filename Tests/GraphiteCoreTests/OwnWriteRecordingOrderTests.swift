/**
 * File: OwnWriteRecordingOrderTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: What a replacement or a copied folder left is recorded on Graphite's presenter before the drive's cache is
 *              flushed, so a report macOS makes during the flush finds it (HUNT-368).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import Synchronization
@testable import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class OwnWriteRecordingOrderTests: XCTestCase {
    /// A presenter not registered with macOS, which keeps what each write left.
    private final class Presenter: NSObject, NSFilePresenter, OwnWriteRecording, Sendable {
        let presentedItemURL: URL? = nil
        let presentedItemOperationQueue = OperationQueue()
        private let recorded = Mutex<[String: FileWriteFingerprint]>([:])

        func recordOwnWrite(at url: URL) {
            let fingerprint = FileWriteFingerprint.read(url)
            recorded.withLock { recorded in recorded[url.lastPathComponent] = fingerprint }
        }
        func fingerprint(of url: URL) -> FileWriteFingerprint? { recorded.withLock { recorded in recorded[url.lastPathComponent] } }
    }

    /// Whether each flushed item was recorded, as it was then, when its flush began.
    private final class Flushes: Sendable {
        private let wereRecorded = Mutex<[Bool]>([])
        func add(_ wasRecorded: Bool) { wereRecorded.withLock { flushes in flushes.append(wasRecorded) } }
        var all: [Bool] { wereRecorded.withLock { flushes in flushes } }
    }

    private func writer(presenter: Presenter, flushes: Flushes) -> AtomicFileWriter {
        AtomicFileWriter(filePresenter: presenter, readContents: { location in try Data(contentsOf: location) }, flushFolder: { location in
            let written = FileWriteFingerprint.read(location)
            flushes.add(written != nil && presenter.fingerprint(of: location) == written)
        })
    }

    func testANewFileAndAReplacementAreRecordedBeforeTheFlush() throws {
        let vault = try TemporaryVault.make(prefix: "OwnWriteOrder", for: self)
        let presenter = Presenter(), flushes = Flushes()
        let writer = writer(presenter: presenter, flushes: flushes)
        let note = vault.location(of: "Note.md")

        let first = try writer.write(Data("First".utf8), to: note, expecting: .absent)
        _ = try writer.write(Data("Second".utf8), to: note, expecting: .revision(first))

        XCTAssertEqual(flushes.all, [true, true])
        XCTAssertEqual(presenter.fingerprint(of: note), FileWriteFingerprint.read(note), "The record still matches after the flush.")
    }

    func testACopiedFolderIsRecordedBeforeTheFlush() throws {
        let vault = try TemporaryVault.make(prefix: "OwnWriteOrder", for: self)
        _ = try vault.writeFile("Course/Note.md", text: "Text")
        let presenter = Presenter(), flushes = Flushes()
        let copy = vault.location(of: "Course 2")

        try writer(presenter: presenter, flushes: flushes).copyFolder(from: vault.location(of: "Course"), to: copy)

        XCTAssertEqual(flushes.all, [true])
        XCTAssertEqual(presenter.fingerprint(of: copy), FileWriteFingerprint.read(copy))
    }
}
