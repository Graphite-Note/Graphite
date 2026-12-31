/**
 * File: WriteAsAnotherProgramWritesTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: A file that another program writes while Graphite looks at it, just before replacing it, is not written over.
 *
 * Authors: Bahey Shalash
 * Version: 0.12
 * Date: 31/12/2026
 */

import Foundation
import Synchronization
import XCTest
@testable import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class WriteAsAnotherProgramWritesTests: XCTestCase {
    /// A writer under which another program acts once, right after the file to be replaced was read.
    private func writer(anotherProgram act: @escaping @Sendable (URL) throws -> Void) -> AtomicFileWriter {
        let hasActed = Mutex(false)
        return AtomicFileWriter(filePresenter: nil, readContents: { location in try Data(contentsOf: location) }, readRevision: { location in
            let revision = try FileRevision.read(location)
            let isFirst = hasActed.withLock { hasActed in
                defer { hasActed = true }
                return !hasActed
            }
            if isFirst { try act(location) }
            return revision
        })
    }

    func testAFileReplacedOrRewrittenAfterItWasReadIsNotWrittenOver() throws {
        let vault = try TemporaryVault.make(prefix: "WrittenMeanwhile", for: self)
        let note = vault.location(of: "Note.md"), other = vault.location(of: "Other.md")
        let ways: [@Sendable (URL) throws -> Void] = [
            { location in // As git and a sync do.
                try Data("Theirs".utf8).write(to: other)
                XCTAssertEqual(rename(other.path, location.path), 0)
            },
            { location in try Data("Theirs".utf8).write(to: location) },
        ]
        for way in ways {
            try Data("Before".utf8).write(to: note)
            XCTAssertThrowsError(try writer(anotherProgram: way).write(Data("Mine".utf8), to: note, expecting: .revision(.of(Data("Before".utf8))))) { error in
                XCTAssertEqual(error as? GraphiteError, .conflict)
            }
            XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "Theirs")
        }
    }

    /// One of several files written side by side is written by another program meanwhile: it keeps that text, the others are written.
    func testAFileWrittenMeanwhileIsRefusedAloneAmongSeveralWrittenTogether() throws {
        let vault = try TemporaryVault.make(prefix: "WrittenTogetherMeanwhile", for: self)
        let locations = (0..<20).map { number in vault.location(of: "Note \(number).md") }
        for location in locations { try Data("Before".utf8).write(to: location) }
        let results = writer { location in try Data("Theirs".utf8).write(to: location) }
            .writeTogether(locations.map { location in (Data("Mine".utf8), location, .revision(.of(Data("Before".utf8)))) })
        var refusedCount = 0
        for (location, result) in zip(locations, results) {
            let text = try String(contentsOf: location, encoding: .utf8)
            switch result {
            case .success(let revision):
                XCTAssertEqual(revision, .of(Data("Mine".utf8)))
                XCTAssertEqual(text, "Mine")
            case .failure(let error):
                refusedCount += 1
                XCTAssertEqual(error as? GraphiteError, .conflict)
                XCTAssertEqual(text, "Theirs")
            }
        }
        XCTAssertEqual(refusedCount, 1)
    }

    /// Another program replaces the file at any moment of the save, which HUNT-1990 is about: its version is in the file
    /// after, whether the save came before it or was refused.
    func testAFileReplacedAtAnyMomentOfASaveIsNeverLost() throws {
        let vault = try TemporaryVault.make(prefix: "WrittenAnyMoment", for: self)
        let note = vault.location(of: "Note.md"), other = vault.location(of: "Other.md")
        let before = Data("Before".utf8), writer = AtomicFileWriter()
        var lostCount = 0
        for round in 0..<600 {
            try before.write(to: note)
            try Data("Theirs".utf8).write(to: other)
            let finished = DispatchSemaphore(value: 0)
            Thread.detachNewThread {
                let moment = ContinuousClock.now + .microseconds(round % 60 * 40) // Over the 2.4 ms a save takes or so.
                while ContinuousClock.now < moment {} // A sleep that short lasts longer.
                rename(other.path, note.path)
                finished.signal()
            }
            do {
                try writer.write(Data("Mine".utf8), to: note, expecting: .revision(.of(before)), flushesDriveCache: false)
            } catch GraphiteError.conflict {} // The other program was first.
            finished.wait()
            if try String(contentsOf: note, encoding: .utf8) != "Theirs" { lostCount += 1 }
        }
        XCTAssertEqual(lostCount, 0)
    }

    func testAFileGivenANewDateMeanwhileIsWritten() throws {
        let vault = try TemporaryVault.make(prefix: "DatedMeanwhile", files: ["Note.md": "Before"], for: self)
        let note = vault.location(of: "Note.md")
        let writer = writer { location in
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: location.path)
        }
        _ = try writer.write(Data("Mine".utf8), to: note, expecting: .revision(.of(Data("Before".utf8))))
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "Mine")
    }
}
