/**
 * File: LockedItemChangeTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A file or folder locked in the Finder: its copies can be written in, a move or a deletion that is refused
 *              names it, and a folder whose copy fails part way, or an item that cannot go to a new folder, leaves nothing
 *              behind.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import XCTest
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif

final class LockedItemChangeTests: XCTestCase {
    private func setLocked(_ isLocked: Bool, _ location: URL) throws {
        var location = location, values = URLResourceValues()
        values.isUserImmutable = isLocked
        try location.setResourceValues(values)
    }

    private func isLocked(_ location: URL) throws -> Bool {
        try URL(fileURLWithPath: location.path).resourceValues(forKeys: [.isUserImmutableKey]).isUserImmutable == true
    }

    /// The staged copy kept the lock, so it could not be moved into place: importing, attaching and Make a Copy all failed.
    func testACopyOfALockedFileOrFolderIsMadeAndIsNotLocked() async throws {
        let vault = try TemporaryVault.make(prefix: "Locked", files: ["Slides.pdf": "pages", "Course/Lecture.md": "text"], for: self)
        let store = VaultStore(root: vault.root)
        for (name, copyName, fileInCopy) in [("Slides.pdf", "Slides 1.pdf", "Slides 1.pdf"), ("Course", "Course 1", "Course 1/Lecture.md")] {
            let original = vault.location(of: name)
            try setLocked(true, original)
            defer { try? setLocked(false, original) } // For the clean-up alone.

            let copy = try await store.duplicate(try VaultPath(name))

            XCTAssertEqual(copy.rawValue, copyName)
            XCTAssertFalse(try isLocked(vault.location(of: copyName)))
            XCTAssertTrue(try isLocked(original), "The file it was made of stays as it was.")
            XCTAssertTrue(FileManager.default.fileExists(atPath: vault.location(of: fileInCopy).path))
        }
    }

    /// Made beside the vault first, the copy of a folder without write rights could not be moved into place.
    func testAFolderWithoutWriteRightsIsCopied() async throws {
        let vault = try TemporaryVault.make(prefix: "Locked", files: ["Course/Lecture.md": "text"], for: self)
        let original = vault.location(of: "Course")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: original.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: original.path) } // For the clean-up alone.

        _ = try await VaultStore(root: vault.root).duplicate(try VaultPath("Course"))

        XCTAssertEqual(try String(contentsOf: vault.location(of: "Course 1/Lecture.md"), encoding: .utf8), "text")
        XCTAssertFalse(FileManager.default.isWritableFile(atPath: original.path), "The folder it was made of stays as it was.")
    }

    /// The message was of a vault that is locked or read-only.
    func testACopyOfAnUnreadableFileNamesThatFile() async throws {
        let vault = try TemporaryVault.make(prefix: "Locked", files: ["Course/B.md": "b"], for: self)
        let unreadable = vault.location(of: "Course/B.md")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path) } // For the clean-up alone.
        for name in ["Course", "Course/B.md"] {
            do {
                _ = try await VaultStore(root: vault.root).duplicate(try VaultPath(name))
                XCTFail("The file cannot be read.")
            } catch {
                XCTAssertEqual((error as? CocoaError)?.code, .fileReadNoPermission, name)
                XCTAssertEqual(WriteFailure.reason(of: error), "You have no permission to read “B.md”.", name)
            }
        }
    }

    /// Two files of three were left in a "Course 1" that looked like a whole copy.
    func testAFolderWhoseCopyFailsPartWayLeavesNothing() async throws {
        let vault = try TemporaryVault.make(prefix: "Locked", files: ["Course/A.md": "a", "Course/B.md": "b", "Course/C.md": "c"], for: self)
        let unreadable = vault.location(of: "Course/B.md")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: unreadable.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: unreadable.path) } // For the clean-up alone.

        do {
            _ = try await VaultStore(root: vault.root).duplicate(try VaultPath("Course"))
            XCTFail("One of its files cannot be read.")
        } catch {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.root.path), ["Course"])
    }

    /// The system's own words are "The operation couldn't be completed. Operation not permitted".
    func testARefusedMoveOrDeletionNamesTheItemAndLeavesItInPlace() async throws {
        let vault = try TemporaryVault.make(prefix: "Locked", files: ["Lecture.md": "text", "Course/Notes.md": ""], for: self)
        let store = VaultStore(root: vault.root), note = try VaultPath("Lecture.md"), location = vault.location(of: "Lecture.md")
        try setLocked(true, location)
        defer { try? setLocked(false, location) } // For the clean-up alone.

        func assertRefusal(_ participle: String, _ change: () async throws -> Void) async {
            do {
                try await change()
                XCTFail("The note is locked.")
            } catch {
                XCTAssertEqual(error as? GraphiteError,
                               .unavailable("“Lecture.md” could not be \(participle): it is locked, or a folder it is in or goes to is read-only."))
            }
        }
        await assertRefusal("moved or renamed") { try await store.move(note, to: try VaultPath("Course/Lecture.md")) }
        await assertRefusal("deleted") { _ = try await store.delete(note, method: .vaultTrash) }
        await assertRefusal("deleted") { _ = try await store.delete(note, method: .permanent) }
        XCTAssertEqual(try String(contentsOf: location, encoding: .utf8), "text")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "Course/Lecture.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: ".trash").path), "The trash made for the deletion went again.")

        await assertRefusal("moved or renamed") { try await store.move(note, to: try VaultPath("New/Week 1/Lecture.md")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "New").path), "So did the folders made for the move.")
    }
}
