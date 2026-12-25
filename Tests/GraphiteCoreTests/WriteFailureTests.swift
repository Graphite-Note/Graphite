/**
 * File: WriteFailureTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: A write refused by a full disk or a folder without write rights names the person's file, not the made-up
 *              name it was written under first, and leaves nothing behind; nor does a save in a folder or a vault that is gone.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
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

    /// Foundation words a fault of the disk, and a file it is too small for, as an unknown error of the made-up name.
    func testAFaultOfTheDiskIsToldWithTheNameOfTheFileThatWasSaved() throws {
        let vault = try TemporaryVault.make(prefix: "WriteFailure", for: self)
        let note = vault.location(of: "Lecture.md")
        let faults: [any Error] = [CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: "/.8AF77F19.tmp"]), POSIXError(.EIO), POSIXError(.EFBIG)]
        for fault in faults {
            XCTAssertThrowsError(try AtomicFileWriter().replace(note, expecting: .absent) { _ in throw fault }) { error in
                XCTAssertEqual(nameTold(by: error), "Lecture.md", "\(fault)")
            }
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

    /// The vault deleted in the Finder while a note is typed in: the banner told of a “.8AF77F19-….tmp” that doesn't exist.
    func testASaveInAVaultWhoseFolderIsGoneNamesTheNoteAndMakesNothing() async throws {
        let vault = try TemporaryVault.make(prefix: "WriteFailure", for: self)
        let store = VaultStore(root: vault.root)
        let note = try VaultPath("Lecture.md")
        let revision = try await store.save(Data("text".utf8), at: note, expecting: .absent)
        try FileManager.default.removeItem(at: vault.root)

        for expecting in [WriteExpectation.revision(revision), .absent] {
            do {
                _ = try await store.save(Data("more text".utf8), at: note, expecting: expecting)
                XCTFail("There is no folder to save in.")
            } catch {
                XCTAssertEqual(error as? VaultFolderProblem, .isGoneForSaving(fileName: "Lecture.md"))
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.root.path))
    }

    /// The same with the note's folder alone gone, thrown out in the Finder or in another window. The open note is then gone as
    /// when it alone was deleted, a conflict, whose banner offers to keep the text in a copy.
    func testASaveInAFolderThatIsGoneIsAConflictWithTheOpenNoteAndNamesTheFolderToANewOne() async throws {
        let vault = try TemporaryVault.make(prefix: "WriteFailure", for: self)
        let store = VaultStore(root: vault.root)
        let note = try VaultPath("Course/Lecture.md")
        try await store.createDirectory(note.parent)
        let revision = try await store.save(Data("text".utf8), at: note, expecting: .absent)
        try FileManager.default.removeItem(at: vault.location(of: "Course"))

        do {
            _ = try await store.save(Data("more text".utf8), at: note, expecting: .revision(revision))
            XCTFail("There is no folder to save in.")
        } catch { XCTAssertEqual(error as? GraphiteError, .conflict) }
        do {
            _ = try await store.save(Data("more text".utf8), at: note, expecting: .absent)
            XCTFail("There is no folder to save in.")
        } catch {
            XCTAssertEqual(error as? VaultFolderProblem, .innerFolderIsGoneForSaving(file: note))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "Course").path))

        let copy = try await store.separateCopyPath(of: note, fileExtension: "md")
        _ = try await store.save(Data("more text".utf8), at: copy, expecting: .absent)
        XCTAssertEqual(try String(contentsOf: vault.location(of: copy.rawValue), encoding: .utf8), "more text", "The copy has its folder made again.")
    }

    func testAnyOtherFailureStaysAsItIs() throws {
        let vault = try TemporaryVault.make(prefix: "WriteFailure", for: self)
        XCTAssertThrowsError(try AtomicFileWriter().replace(vault.location(of: "Lecture.md"), expecting: .absent) { _ in throw GraphiteError.conflict }) { error in
            XCTAssertEqual(error as? GraphiteError, .conflict)
        }
    }
}
