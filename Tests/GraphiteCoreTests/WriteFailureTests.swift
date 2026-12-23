/**
 * File: WriteFailureTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A write refused by a full disk or a folder without write rights names the person's file, not the made-up
 *              name it was written under first, and leaves nothing behind.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import XCTest
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class WriteFailureTests: XCTestCase {
    /// The item Foundation's message names.
    private func nameTold(by error: any Error) -> String? {
        ((error as NSError).userInfo[NSFilePathErrorKey] as? String).map { path in URL(fileURLWithPath: path).lastPathComponent }
    }

    /// What Foundation reports when the disk fills up as the staged copy is written (measured on a full disk image).
    func testAFullDiskIsToldWithTheNameOfTheFileThatWasSaved() throws {
        let vault = try TemporaryVault.make(prefix: "WriteFailure", for: self)
        let note = vault.location(of: "Lecture.md")

        XCTAssertThrowsError(try AtomicFileWriter().replace(note, expecting: .absent) { staging in
            try Data("part".utf8).write(to: staging)
            throw CocoaError(.fileWriteOutOfSpace, userInfo: [NSFilePathErrorKey: staging.path])
        }) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteOutOfSpace)
            XCTAssertEqual(nameTold(by: error), "Lecture.md")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.root.path), [])
    }

    func testANewFileOrFolderInAFolderWithoutWriteRightsIsNamed() throws {
        let vault = try TemporaryVault.make(prefix: "WriteFailure", for: self)
        let folder = vault.location(of: "Course")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // For the clean-up alone.
        let writer = AtomicFileWriter()

        XCTAssertThrowsError(try writer.write(Data("text".utf8), to: folder.appendingPathComponent("Lecture.md"), expecting: .absent)) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteNoPermission)
            XCTAssertEqual(nameTold(by: error), "Lecture.md")
        }
        XCTAssertThrowsError(try writer.createDirectory(at: folder.appendingPathComponent("Week 1"))) { error in
            XCTAssertEqual(nameTold(by: error), "Week 1")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    func testAnyOtherFailureStaysAsItIs() throws {
        let vault = try TemporaryVault.make(prefix: "WriteFailure", for: self)
        XCTAssertThrowsError(try AtomicFileWriter().replace(vault.location(of: "Lecture.md"), expecting: .absent) { _ in throw GraphiteError.conflict }) { error in
            XCTAssertEqual(error as? GraphiteError, .conflict)
        }
    }
}
