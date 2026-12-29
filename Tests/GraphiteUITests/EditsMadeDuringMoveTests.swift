/**
 * File: EditsMadeDuringMoveTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: What was typed or drawn while a file moved reaches the file at its new place, or a copy beside it
 *              when the file is another version by then.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class EditsMadeDuringMoveTests: XCTestCase {
    private func makeVault(files: [String: String]) throws -> TemporaryVault {
        try TemporaryVault.make(prefix: "EditsMadeDuringMove", files: files, for: self)
    }

    private func makeBlankPDF() throws -> Data {
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1)
    }

    private func text(_ path: String, in vault: TemporaryVault) throws -> String {
        try String(contentsOf: vault.location(of: path), encoding: .utf8)
    }

    func testTextTypedOverTheVersionThatMovedIsSavedInTheFile() async throws {
        let vault = try makeVault(files: ["Moved/Note.md": "before"]), store = VaultStore(root: vault.root), path = try VaultPath("Moved/Note.md")
        let revision = try await store.read(path).revision
        let saved = await EditsMadeDuringMove(store: store).save([
            EditDuringMove(newPath: path, data: Data("before and after".utf8), revisionBeforeMove: revision)
        ])
        XCTAssertEqual(saved.writtenPaths, [path])
        XCTAssertEqual(saved.problems, [])
        XCTAssertEqual(try text("Moved/Note.md", in: vault), "before and after")
    }

    func testTextTypedOverAnotherVersionGoesToACopyAndBothStay() async throws {
        let vault = try makeVault(files: ["Moved/Note.md": "before"]), store = VaultStore(root: vault.root), path = try VaultPath("Moved/Note.md")
        let revision = try await store.read(path).revision
        try vault.writeFile("Moved/Note.md", text: "links rewritten")
        let saved = await EditsMadeDuringMove(store: store).save([
            EditDuringMove(newPath: path, data: Data("typed".utf8), revisionBeforeMove: revision)
        ])
        let copyPath = try XCTUnwrap(saved.writtenPaths.first)
        XCTAssertEqual(saved.writtenPaths.count, 1)
        XCTAssertEqual(copyPath.parent, path.parent)
        XCTAssertNotEqual(copyPath, path)
        XCTAssertEqual(saved.problems, [MoveMessages.savedSeparately(fileName: "Note.md", copyName: copyPath.name)])
        XCTAssertEqual(try text("Moved/Note.md", in: vault), "links rewritten")
        XCTAssertEqual(try text(copyPath.rawValue, in: vault), "typed")
    }

    func testTextOfANoteThatCouldNotBeReadBeforeItMovedNeverReplacesTheFile() async throws {
        let vault = try makeVault(files: ["Note.md": "in the file"]), store = VaultStore(root: vault.root), path = try VaultPath("Note.md")
        let saved = await EditsMadeDuringMove(store: store).save([
            EditDuringMove(newPath: path, data: Data("typed".utf8), revisionBeforeMove: nil)
        ])
        XCTAssertEqual(try text("Note.md", in: vault), "in the file")
        XCTAssertEqual(try text(try XCTUnwrap(saved.writtenPaths.first).rawValue, in: vault), "typed")
    }

    func testTextThatNoFileTakesIsToldAndTheNextEditIsStillSaved() async throws {
        let vault = try makeVault(files: ["Kept.md": "before", "Locked/Other.md": ""]), store = VaultStore(root: vault.root)
        let kept = try VaultPath("Kept.md"), locked = vault.location(of: "Locked")
        let revision = try await store.read(kept).revision
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) } // The folder is removed after the test.
        let saved = await EditsMadeDuringMove(store: store).save([
            EditDuringMove(newPath: try VaultPath("Locked/Note.md"), data: Data("lost?".utf8), revisionBeforeMove: nil),
            EditDuringMove(newPath: kept, data: Data("after".utf8), revisionBeforeMove: revision)
        ])
        XCTAssertEqual(saved.writtenPaths, [kept])
        XCTAssertEqual(saved.problems.count, 1)
        XCTAssertTrue(saved.problems.first?.hasPrefix("The changes made to “Note.md” while it moved could not be saved.") == true, "\(saved.problems)")
        XCTAssertEqual(try text("Kept.md", in: vault), "after")
    }

    func testAPDFLeftInTheOldFolderIsCopiedBesideTheFileAtItsNewPlace() async throws {
        let oldVault = try makeVault(files: ["Other.md": ""]), newVault = try makeVault(files: ["Course/Other.md": ""])
        let oldLocation = try oldVault.writeFile("Slides.pdf", data: makeBlankPDF())
        let session = try await PDFSession.open(oldLocation)
        try await session.importPages(from: oldLocation, at: 1)
        XCTAssertTrue(session.hasUnsavedChanges)
        let saved = await EditsMadeDuringMove(store: VaultStore(root: newVault.root)).saveCopies(of: [session], leftBehindIn: oldVault.root) { oldPath in
            try VaultPath("Course").appending(oldPath.name)
        }
        let copyPath = try XCTUnwrap(saved.writtenPaths.first)
        XCTAssertEqual(copyPath.parent, try VaultPath("Course"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newVault.location(of: copyPath.rawValue).path))
        XCTAssertEqual(saved.problems, [MoveMessages.savedSeparately(fileName: "Slides.pdf", copyName: copyPath.name)])
        XCTAssertFalse(session.hasUnsavedChanges, "Its changes are in the copy.")
    }

    func testAPDFOutsideTheOldFolderIsToldAsNotSaved() async throws {
        let vault = try makeVault(files: ["Other.md": ""]), elsewhere = try makeVault(files: [:])
        let location = try elsewhere.writeFile("Slides.pdf", data: makeBlankPDF())
        let session = try await PDFSession.open(location)
        let saved = await EditsMadeDuringMove(store: VaultStore(root: vault.root)).saveCopies(of: [session], leftBehindIn: vault.root) { oldPath in oldPath }
        XCTAssertEqual(saved.writtenPaths, [])
        XCTAssertEqual(saved.problems, [MoveMessages.notSaved(fileName: "Slides.pdf", error: GraphiteError.outsideVault)])
    }
}
