/**
 * File: QuittingDuringCopiesAndImportsTests.swift
 * -----------------------------------------------
 * Layer: Tests
 * Description: Quitting, or closing the window, while files are copied into the vault or another app's notes are imported: what
 *              is typed is saved at once, the files still coming are waited for, and what quitting would lose is named.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class QuittingDuringCopiesAndImportsTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws { testBed.tearDown() }

    /// No autosave runs in a closed window, and a folder of gigabytes takes minutes: the text was in no file until it ended.
    func testAClosedWindowSavesWhatWasTypedBeforeTheCopyEnds() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "One\n"])
        let note = try await note("Lecture.md", in: workspace)
        let copy = copyBeingMade(in: workspace)
        while workspace.workUnderWay.copies.isEmpty { await Task.yield() }
        note.text = "Typed\n"

        let closing = Task { await workspace.saveBeforeWindowCloses() }
        try await waitUntil("the typed text to be saved") { try self.testBed.text(of: "Lecture.md", in: vault) == "Typed\n" }

        XCTAssertFalse(workspace.workUnderWay.copies.isEmpty)
        copy.end.finish()
        let outcome = await closing.value
        XCTAssertEqual(outcome.copied + outcome.notCopied, [])
    }

    /// A note that cannot be saved is safe in its draft; the rest of the files was left out because of it.
    func testANoteThatCannotBeSavedDoesNotEndTheWaitForACopy() async throws {
        let (workspace, vault) = try await testBed.openedWorkspace(files: ["Lecture.md": "One\n"])
        let note = try await note("Lecture.md", in: workspace)
        note.text = "Typed\n"
        try Data("Changed by another app\n".utf8).write(to: vault.appendingPathComponent("Lecture.md"))
        let copy = copyBeingMade(in: workspace)
        while workspace.workUnderWay.copies.isEmpty { await Task.yield() }
        var isCopyStillMade: Bool?

        let quitting = Task {
            defer { isCopyStillMade = !workspace.workUnderWay.copies.isEmpty }
            try await workspace.saveBeforeQuitting()
        }
        try await waitUntil("the save to be refused") { note.hasExternalConflict }
        copy.end.finish()

        do {
            try await quitting.value
            XCTFail("The note's own failure is told.")
        } catch { XCTAssertFalse(error.isCancellation) }
        XCTAssertEqual(isCopyStillMade, false)
        let isSafe = await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: false)
        XCTAssertTrue(isSafe, "The text is in its draft.")
    }

    /// Graphite quit in the middle of an import, and nobody heard that the rest of the notes was missing.
    func testQuittingWaitsForAnImportFromAnotherAppAndNamesIt() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "One\n"])
        let end = startImport(in: workspace)

        XCTAssertTrue(workspace.hasMoreToSaveBeforeQuitting)
        XCTAssertEqual(workspace.lossesByQuittingNow(), ["The rest of the import from another app: notes not in the vault yet are left out."])
        let isSafeDuringTheImport = await workspace.keepUnsavedDocumentsBeforeQuitting(writesPDFCopies: false)
        XCTAssertFalse(isSafeDuringTheImport)

        let quitting = Task { try await workspace.saveBeforeQuitting() }
        end.finish()
        try await quitting.value
        XCTAssertFalse(workspace.hasMoreToSaveBeforeQuitting)
        XCTAssertEqual(workspace.lossesByQuittingNow(), [])
    }

    /// Its card, with Resume, goes with the window: paused for good, it kept Graphite from quitting.
    func testAnImportPausedInAWindowThatClosesGoesOn() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Lecture.md": "One\n"])
        let end = startImport(in: workspace)
        workspace.noteAppImport?.pauseImport()

        let closing = Task { await workspace.saveAndLetGoOfClosedWindow() }
        try await waitUntil("the import to go on") {
            if case .importing(_, isPaused: false, isCancelling: false) = workspace.noteAppImport?.state { true } else { false }
        }
        XCTAssertTrue(workspace.openWindow.hasMoreToSave(), "Quitting still waits for it.")
        end.finish()
        await closing.value
    }

    // MARK: Helpers

    private func note(_ rawPath: String, in workspace: WorkspaceModel) async throws -> MarkdownSession {
        let path = try VaultPath(rawPath)
        await workspace.open(path)
        return try XCTUnwrap(workspace.openMarkdownSession(at: path))
    }

    /// A copy into the vault that lasts until `end` finishes.
    private func copyBeingMade(in workspace: WorkspaceModel) -> (end: AsyncStream<Void>.Continuation, task: Task<Void, Never>) {
        let stream = AsyncStream<Void>.makeStream()
        return (stream.continuation, Task { await workspace.workUnderWay.copies.including { for await _ in stream.stream {} } })
    }

    /// An import that lasts until the returned stream finishes.
    private func startImport(in workspace: WorkspaceModel) -> AsyncStream<Void>.Continuation {
        let stream = AsyncStream<Void>.makeStream()
        workspace.noteAppImport = NoteAppImportSession(pause: NoteAppImportPause()) { progress in
            progress.yield(NoteAppImportProgress())
            for await _ in stream.stream {}
            return NoteAppImportSummary()
        }
        return stream.continuation
    }
}
