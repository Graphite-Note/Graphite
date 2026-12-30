/**
 * File: FileExchangeTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A file replaced by exchanging it with its new version: what another program wrote in that moment stays, and
 *              so do the file's tags, dates and rights.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import Foundation
import Synchronization
import XCTest
@testable import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class FileExchangeTests: XCTestCase {
    /// A writer whose exchanges run `step`, told which one it is, from 1.
    private func writer(_ step: @escaping @Sendable (_ number: Int, _ stagedPath: String, _ destinationPath: String) -> Int32?) -> AtomicFileWriter {
        let exchangeCount = Mutex(0)
        return AtomicFileWriter(filePresenter: nil, readContents: { location in try Data(contentsOf: location) }, exchangeFiles: { stagedPath, destinationPath in
            let number = exchangeCount.withLock { count in
                count += 1
                return count
            }
            return step(number, stagedPath, destinationPath)
        })
    }

    /// As git and a sync do: a new file takes the place of the one there.
    private static func replaceFile(at path: String, with text: String) {
        let other = path + ".other"
        XCTAssertNoThrow(try Data(text.utf8).write(to: URL(fileURLWithPath: other)))
        XCTAssertEqual(rename(other, path), 0)
    }

    private func write(_ text: String, over earlierText: String, at location: URL, with writer: AtomicFileWriter) throws {
        _ = try writer.write(Data(text.utf8), to: location, expecting: .revision(.of(Data(earlierText.utf8))))
    }

    private func names(in vault: TemporaryVault) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: vault.root.path).sorted()
    }

    private func assertConflict(_ writing: () throws -> Void, line: UInt = #line) {
        XCTAssertThrowsError(try writing(), line: line) { error in XCTAssertEqual(error as? GraphiteError, .conflict, line: line) }
    }

    func testAVersionWrittenRightBeforeTheExchangeStays() throws {
        let vault = try TemporaryVault.make(prefix: "Exchange", for: self)
        let note = vault.location(of: "Note.md")
        let ways: [@Sendable (String) throws -> Void] = [
            { path in Self.replaceFile(at: path, with: "Theirs") },
            { path in try Data("Theirs".utf8).write(to: URL(fileURLWithPath: path)) },
        ]
        for way in ways {
            try Data("Before".utf8).write(to: note)
            assertConflict {
                try write("Mine", over: "Before", at: note, with: writer { number, stagedPath, destinationPath in
                    if number == 1 { do { try way(destinationPath) } catch { XCTFail("The other program could not write: \(error)") } }
                    return FileExchange.bySystem(stagedPath, destinationPath)
                })
            }
            XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "Theirs")
            XCTAssertEqual(try names(in: vault), ["Note.md"])
        }
    }

    func testTheSameTextWrittenAgainRightBeforeTheExchangeIsReplaced() throws {
        let vault = try TemporaryVault.make(prefix: "ExchangeSame", files: ["Note.md": "Before"], for: self)
        let note = vault.location(of: "Note.md")
        try write("Mine", over: "Before", at: note, with: writer { _, stagedPath, destinationPath in
            Self.replaceFile(at: destinationPath, with: "Before")
            return FileExchange.bySystem(stagedPath, destinationPath)
        })
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "Mine")
        XCTAssertEqual(try names(in: vault), ["Note.md"])
    }

    /// The other program writes once more while its first version is put back: both of its versions are there after.
    func testTwoVersionsWrittenMeanwhileAreBothKept() throws {
        let vault = try TemporaryVault.make(prefix: "ExchangeTwice", files: ["Note.md": "Before"], for: self)
        let note = vault.location(of: "Note.md")
        assertConflict {
            try write("Mine", over: "Before", at: note, with: writer { number, stagedPath, destinationPath in
                Self.replaceFile(at: destinationPath, with: "Theirs \(number)")
                return FileExchange.bySystem(stagedPath, destinationPath)
            })
        }
        let names = try names(in: vault)
        XCTAssertEqual(names.count, 2, "\(names)")
        XCTAssertTrue(names.contains { name in name.hasPrefix("Note (Conflicted copy") && name.hasSuffix(".md") }, "\(names)")
        let texts = try names.map { name in try String(contentsOf: vault.location(of: name), encoding: .utf8) }
        XCTAssertEqual(Set(texts), ["Theirs 1", "Theirs 2"])
    }

    func testAVersionThatCannotGoBackIsKeptBesideTheFile() throws {
        let vault = try TemporaryVault.make(prefix: "ExchangeRefused", files: ["Note.md": "Before"], for: self)
        let note = vault.location(of: "Note.md")
        assertConflict {
            try write("Mine", over: "Before", at: note, with: writer { number, stagedPath, destinationPath in
                guard number == 1 else { return EIO }
                Self.replaceFile(at: destinationPath, with: "Theirs")
                return FileExchange.bySystem(stagedPath, destinationPath)
            })
        }
        let copy = try XCTUnwrap(try names(in: vault).first { name in name.contains("Conflicted copy") })
        XCTAssertEqual(try String(contentsOf: vault.location(of: copy), encoding: .utf8), "Theirs")
    }

    func testAFileDeletedRightBeforeTheExchangeIsNotMadeAgain() throws {
        let vault = try TemporaryVault.make(prefix: "ExchangeDeleted", files: ["Note.md": "Before"], for: self)
        let note = vault.location(of: "Note.md")
        assertConflict {
            try write("Mine", over: "Before", at: note, with: writer { _, stagedPath, destinationPath in
                unlink(destinationPath)
                return FileExchange.bySystem(stagedPath, destinationPath)
            })
        }
        XCTAssertEqual(try names(in: vault), [])
    }

    func testAVolumeWithoutTheExchangeReplacesAsBefore() throws {
        let vault = try TemporaryVault.make(prefix: "ExchangeUnsupported", files: ["Note.md": "Before"], for: self)
        let note = vault.location(of: "Note.md")
        try write("Mine", over: "Before", at: note, with: writer { _, _, _ in ENOTSUP })
        XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "Mine")
        XCTAssertEqual(try names(in: vault), ["Note.md"])
    }

    /// With and without the exchange a file has the same tags, dates and rights after.
    func testTheFileKeepsItsTagsDatesAndRights() throws {
        let created = Date(timeIntervalSince1970: 1_600_000_000)
        for isExchanged in [true, false] {
            let vault = try TemporaryVault.make(prefix: "ExchangeMetadata", files: ["Note.md": "Before"], for: self)
            let note = vault.location(of: "Note.md")
            try FileManager.default.setAttributes([.creationDate: created, .posixPermissions: 0o640], ofItemAtPath: note.path)
            XCTAssertEqual(setxattr(note.path, "com.graphite.test", "kept", 4, 0, 0), 0)
            let hasExchanged = Mutex(false)
            try write("Mine", over: "Before", at: note, with: writer { _, stagedPath, destinationPath in
                guard isExchanged else { return ENOTSUP }
                hasExchanged.withLock { hasExchanged in hasExchanged = true }
                return FileExchange.bySystem(stagedPath, destinationPath)
            })
            XCTAssertEqual(hasExchanged.withLock { hasExchanged in hasExchanged }, isExchanged)
            XCTAssertEqual(try String(contentsOf: note, encoding: .utf8), "Mine")
            let attributes = try FileManager.default.attributesOfItem(atPath: note.path)
            XCTAssertEqual(attributes[.creationDate] as? Date, created)
            XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o640)
            XCTAssertGreaterThan(try XCTUnwrap(attributes[.modificationDate] as? Date), created, "It was written now.")
            XCTAssertEqual(getxattr(note.path, "com.graphite.test", nil, 0, 0, 0), 4)
        }
    }
}
