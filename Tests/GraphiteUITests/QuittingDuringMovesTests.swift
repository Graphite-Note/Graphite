/**
 * File: QuittingDuringMovesTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: Quitting right after a rename or a move waits until the item has moved and the notes linking to it name its
 *              new place, or until a property has its new name in every note.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class QuittingDuringMovesTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    func testQuittingRightAfterARenameWaitsForTheLinksToIt() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: [
            "Lecture.md": "Text\n", "First.md": "See [[Lecture]].\n", "Second.md": "And [[Lecture]].\n",
            ".obsidian/app.json": #"{"alwaysUpdateLinks":true}"#
        ])
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished } // A rename is refused before.
        var hasRenameEnded = false
        let rename = Task {
            defer { hasRenameEnded = true }
            await workspace.rename(try VaultPath("Lecture.md"), to: "Seminar")
        }
        // Looked for at each turn: it can be over in a moment.
        while workspace.workUnderWay.changesAskedFor.isEmpty, !hasRenameEnded { await Task.yield() }

        try await workspace.openWindow.saveOpenDocuments()

        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.appendingPathComponent("Seminar.md").path))
        XCTAssertEqual(try testBed.text(of: "First.md", in: vault), "See [[Seminar]].\n")
        XCTAssertEqual(try testBed.text(of: "Second.md", in: vault), "And [[Seminar]].\n")
        try await rename.value
    }

    /// Quitting goes on after five seconds with what is safe in drafts, and no draft holds the links still to be written.
    func testGraphiteStaysOpenWhileAMoveIsChangingFiles() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text\n"])

        let isSafeDuringTheMove = await workspace.workUnderWay.changesOfFiles.including {
            await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: false)
        }
        let isSafeAfterwards = await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: false)

        XCTAssertFalse(isSafeDuringTheMove)
        XCTAssertTrue(isSafeAfterwards)
    }

    /// What is saved before the item moves takes a moment, in which quitting dropped the answered move.
    func testAnAnsweredMoveCountsFromTheAnswerOn() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text\n", "First.md": "See [[Lecture]].\n"])
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        await workspace.rename(try VaultPath("Lecture.md"), to: "Seminar")
        let question = try XCTUnwrap(workspace.linkUpdateQuestions.current)
        let answering = Task { await workspace.resolve(question, updatesLinks: true, alwaysUpdates: true) }
        while workspace.linkUpdateQuestions.current != nil { await Task.yield() }
        XCTAssertTrue(workspace.hasMoreToSaveBeforeQuitting)

        try await workspace.openWindow.saveOpenDocuments()

        XCTAssertEqual(try testBed.text(of: "First.md", in: vault), "See [[Seminar]].\n")
        XCTAssertFalse(workspace.hasMoreToSaveBeforeQuitting)
        await answering.value
    }

    /// Quitting between two notes left the property's old name in the rest.
    func testQuittingWaitsForAPropertyRenamedInEveryNote() async throws {
        let notes = (1...20).map { number in ("Note \(number).md", "---\nrating: \(number)\n---\n") }
        let (workspace, vault) = try await testBed.openedWorkspace(files: Dictionary(uniqueKeysWithValues: notes))
        try await waitUntil("the vault to be read") { workspace.indexScan.hasFinished }
        var hasRenamingEnded = false
        let renaming = Task {
            await workspace.renameProperty("rating", to: "score")
            hasRenamingEnded = true
        }
        while workspace.workUnderWay.changesAskedFor.isEmpty, !hasRenamingEnded { await Task.yield() }

        try await workspace.openWindow.saveOpenDocuments()

        for (name, _) in notes { XCTAssertTrue(try testBed.text(of: name, in: vault).contains("score:"), name) }
        await renaming.value
    }

    /// Quit in the middle of a drop of many files, Graphite left the rest of them out without a word.
    func testQuittingWaitsForFilesBeingImportedAndACopyBeingMade() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Course/Lecture.md": "Text\n"])
        let names = (1...60).map { number in "Slides \(number).txt" }
        let outside = try TemporaryVault.make(prefix: "Outside", files: Dictionary(uniqueKeysWithValues: names.map { name in (name, name) }), for: self)
        let sources = names.map { name in outside.location(of: name) }
        let importing = Task { await workspace.importFiles(from: sources, into: .root) }
        let copying = Task { await workspace.duplicate([try VaultPath("Course")]) }
        while workspace.workUnderWay.copies.isEmpty { await Task.yield() }
        XCTAssertTrue(workspace.openWindow.hasMoreToSave())
        XCTAssertEqual(workspace.lossesByQuittingNow(), ["The files still being copied into the vault: those not there yet are left out."])

        try await workspace.openWindow.saveOpenDocuments()

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: vault.path).filter { name in name.hasPrefix("Slides") }.count, names.count)
        _ = await importing.value
        try await copying.value
        XCTAssertEqual(workspace.lossesByQuittingNow(), [])
    }

    func testWhatQuittingWouldLoseIsNamed() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "Text\n"])
        XCTAssertEqual(workspace.lossesByQuittingNow(), [])
        let release = AsyncStream<Void>.makeStream()
        let save = Task { for await _ in release.stream {} }
        workspace.attachmentSavesUnderWay[UUID()] = save
        let losses = await workspace.workUnderWay.changesOfFiles.including { workspace.lossesByQuittingNow() }
        XCTAssertEqual(losses.count, 2, losses.joined(separator: " "))
        XCTAssertTrue(losses.contains("A file you pasted or dropped, which is not in the vault yet."))
        workspace.attachmentSavesUnderWay = [:]
        release.continuation.finish()
    }
}
