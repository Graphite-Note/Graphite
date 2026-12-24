/**
 * File: CommandLineToolBesideTheAppTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: The graphite command, run as a process of its own, writes files the app has open with unsaved edits:
 *              nothing of either is lost.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI
import PDFKit
import XCTest

@MainActor
final class CommandLineToolBesideTheAppTests: XCTestCase {
    private var processServices: ProcessServices!

    override func setUp() async throws {
        processServices = try IsolatedWorkspaceDevice.make(for: self).makeServices()
    }

    /// The command wrote first: the note is in conflict, and both texts are there to choose from.
    func testUnsavedTextIsKeptWhenTheCommandWritesTheSameNote() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved\n", "Plot.png": "picture"])
        await workspace.open(try VaultPath("Lecture.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "saved\ntyped\n"

        let outcome = try await runCommand(["attach", vault.location(of: "Plot.png").path, "--to", "Lecture.md"], in: vault)
        await workspace.checkOpenDocumentsForExternalChanges()

        let written = try text(of: "Lecture.md", in: vault)
        if outcome.exitCode == 0, note.hasExternalConflict {
            XCTAssertEqual(written, "saved\n![[Plot 1.png]]\n", "The command's change stays in the file.")
            XCTAssertEqual(note.text, "saved\ntyped\n", "The typed text stays in the editor.")
        } else {
            // The app was asked to save before the command read the note, or the command refused a note that had just changed.
            XCTAssertTrue(written.contains("typed"), "\(written) \(outcome.errorOutput)")
            XCTAssertEqual(written.contains("![[Plot 1.png]]"), outcome.exitCode == 0, written)
        }
    }

    /// The app saves between the command's reading and its writing: the command refuses, and leaves no copy behind.
    func testTheCommandRefusesANoteTheAppSavedSinceItWasRead() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved\n", "Plot.png": "picture"])
        let hashWhenRead = try FileRevision.read(vault.location(of: "Lecture.md")).digest
        await workspace.open(try VaultPath("Lecture.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "typed\n"
        try await note.save()

        let outcome = try await runCommand(["attach", vault.location(of: "Plot.png").path, "--to", "Lecture.md", "--expect-hash", hashWhenRead], in: vault)

        XCTAssertEqual(outcome.exitCode, 2)
        XCTAssertEqual(try text(of: "Lecture.md", in: vault), "typed\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "Plot 1.png").path))
    }

    /// The command renames the open note, whose text is not saved yet: the text goes along to the new path.
    func testUnsavedTextFollowsANoteTheCommandMoves() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "saved\n", "Home.md": "[[Lecture]]\n"])
        await workspace.open(try VaultPath("Lecture.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "saved\ntyped\n"

        let outcome = try await runCommand(["move", "Lecture.md", "Course/Sampling.md"], in: vault)
        XCTAssertEqual(outcome.exitCode, 0, outcome.errorOutput)
        XCTAssertEqual(outcome.errorOutput, "", "A move that is done says nothing of a failure.")

        let movedPath = try VaultPath("Course/Sampling.md")
        try await waitUntil { workspace.selection == movedPath }
        try await waitUntil { (try? self.text(of: "Course/Sampling.md", in: vault)) == "saved\ntyped\n" } // Not there until it is saved.
        XCTAssertEqual(try text(of: "Home.md", in: vault), "[[Sampling]]\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "Lecture.md").path))
    }

    /// The command rewrites a link in a note that has unsaved text.
    func testUnsavedTextIsKeptWhenAMoveRewritesTheNotesLinks() async throws {
        let (workspace, vault) = try await makeWorkspace(files: ["Lecture.md": "", "Home.md": "[[Lecture]]\n"])
        await workspace.open(try VaultPath("Home.md"))
        let note = try XCTUnwrap(workspace.markdownSession)
        note.text = "[[Lecture]]\ntyped\n"

        _ = try await runCommand(["move", "Lecture.md", "Sampling.md"], in: vault)
        await workspace.checkOpenDocumentsForExternalChanges()

        let written = try text(of: "Home.md", in: vault)
        XCTAssertTrue(note.text.contains("typed"))
        XCTAssertTrue(note.hasExternalConflict || written.contains("typed"), "Saved, or waiting for a choice: \(written)")
    }

    /// The command turns a page of an open PDF whose ink is not saved yet.
    func testUnsavedInkIsKeptWhenTheCommandChangesThePDF() async throws {
        let (workspace, vault) = try await makeWorkspace(files: [:])
        let location = vault.location(of: "Slides.pdf")
        try writePDF(pageCount: 2, to: location)
        await workspace.open(try VaultPath("Slides.pdf"))
        let session = try XCTUnwrap(workspace.pdfSession)
        try session.apply(.updateInk(inkOnFirstPage()))

        let outcome = try await runCommand(["pdf", "rotate", "Slides.pdf", "--pages", "2"], in: vault)
        await workspace.checkOpenDocumentsForExternalChanges()

        XCTAssertEqual(try rotation(ofPage: 1, in: location), outcome.exitCode == 0 ? 90 : 0, outcome.errorOutput)
        XCTAssertEqual(session.document.page(at: 0)?.annotations.count, 1, "The ink stays on screen.")
        if session.hasExternalConflict {
            XCTAssertTrue(session.hasUnsavedChanges)
            XCTAssertEqual(try inkCount(in: location), 0, "The app does not write over the command's change.")
            let copy = try await session.saveSeparateCopy()
            XCTAssertEqual(try inkCount(in: copy), 1, "The copy offered for the conflict has the ink.")
            XCTAssertEqual(try rotation(ofPage: 1, in: location), 90)
        } else {
            // The app saved before the command read the PDF, or the command refused one that had just changed.
            try await session.save()
            XCTAssertEqual(try inkCount(in: location), 1, outcome.errorOutput)
        }
    }

    // MARK: Helpers

    private func writePDF(pageCount: Int, to location: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        for _ in 0..<pageCount {
            context.beginPDFPage(nil)
            context.endPDFPage()
        }
        context.closePDF()
    }

    private func inkOnFirstPage() -> PDFInkUpdate {
        let stroke = PortableInkStroke(name: "unsaved", segments: [[CGPoint(x: 100, y: 500), CGPoint(x: 300, y: 500)]],
                                       width: 2, red: 0, green: 0, blue: 0, alpha: 1, outline: nil)
        return PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: [stroke], editableRecord: nil)
    }

    private func inkCount(in location: URL) throws -> Int {
        try XCTUnwrap(PDFDocument(url: location)?.page(at: 0)).annotations.count
    }

    private func rotation(ofPage pageIndex: Int, in location: URL) throws -> Int {
        try XCTUnwrap(PDFDocument(url: location)?.page(at: pageIndex)).rotation
    }

    private struct CommandOutcome {
        let exitCode: Int32
        let errorOutput: String
    }

    private func makeWorkspace(files: [String: String]) async throws -> (WorkspaceModel, TemporaryVault) {
        let vault = try TemporaryVault.make(files: files.merging([".obsidian/app.json": "{}"]) { file, _ in file }, for: self)
        let workspace = WorkspaceModel(processServices: processServices, clock: LiveApplicationClock())
        try await workspace.openFolderAsVault(vault.root)
        try await waitUntil { workspace.hasCompletedIndexScan }
        return (workspace, vault)
    }

    /// Runs the built command while the main actor stays free to answer the file coordination it asks for.
    private func runCommand(_ arguments: [String], in vault: TemporaryVault) async throws -> CommandOutcome {
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let process = Process()
        process.executableURL = products.appendingPathComponent("graphite")
        process.arguments = arguments
        process.currentDirectoryURL = vault.root
        // The command's cache goes to a home of the test's own.
        let home = try TemporaryVault.make(prefix: "Home", for: self)
        process.environment = ["HOME": home.root.path, "CFFIXED_USER_HOME": home.root.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { process in
                let errorOutput = String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                continuation.resume(returning: CommandOutcome(exitCode: process.terminationStatus, errorOutput: errorOutput))
            }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
    }

    private func text(of path: String, in vault: TemporaryVault) throws -> String {
        try String(contentsOf: vault.location(of: path), encoding: .utf8)
    }
}
