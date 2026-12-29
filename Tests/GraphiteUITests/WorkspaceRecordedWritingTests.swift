/**
 * File: WorkspaceRecordedWritingTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: PDFs written on while a window records, open, closed, embedded, in another window, renamed or in another
 *              vault: their pages name the recording once it is saved. The recordings are silent files made here; no
 *              microphone is opened and nothing is played.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */

import Foundation
import PDFKit
import XCTest
@testable import GraphiteApple
@testable import GraphiteUI
import GraphiteCore
import GraphiteTestSupport

@MainActor
final class WorkspaceRecordedWritingTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()
    private var recorded: RecordedWritingTestBed { RecordedWritingTestBed(testCase: self, testBed: testBed) }

    override func tearDown() async throws { testBed.tearDown() }

    private func makeVault(pdfs: [String] = ["Optics.pdf"], files: [String: String] = ["Notes.md": "# Notes"]) throws -> URL {
        let vault = try testBed.makeVault(files: files)
        let blank = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3)
        for pdf in pdfs {
            let location = vault.appendingPathComponent(pdf)
            try FileManager.default.createDirectory(at: location.deletingLastPathComponent(), withIntermediateDirectories: true)
            try blank.write(to: location)
        }
        return vault
    }

    /// The pages of the vault's PDF that name the recording at `file`, checked to be in the vault the link says.
    private func pages(of pdf: String, naming file: String = "Lecture.m4a", in vault: URL) throws -> [Int] {
        let address = try XCTUnwrap(SectionLink(filePath: try VaultPath(file)).openingURL(inVaultNamed: vault.lastPathComponent)).absoluteString
        return try RecordedPages.naming(address, in: vault.appendingPathComponent(pdf))
    }

    func testAnOpenPDFsPagesNameTheRecordingAndItIsFoundBesideThePDF() async throws {
        let vault = try makeVault()
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await testBed.open("Optics.pdf", in: window)
        let session = try XCTUnwrap(window.pdfSession)
        try session.writeForTest(onPageAt: 0, y: 80, at: -30)
        try await recorded.record(in: window)
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        try session.writeForTest(onPageAt: 2, y: 100, at: 12)
        try await recorded.stopAndSave(in: window)

        XCTAssertNil(window.errorMessage)
        XCTAssertTrue(window.pdfSession === session, "The PDF stays open as it is.")
        XCTAssertEqual(try pages(of: "Optics.pdf", in: vault), [0, 2])
        let recording = try XCTUnwrap(PDFInkRecordingReader.recordings(at: session.location).first)
        XCTAssertEqual(recording.seconds(ofWritingAt: RecordedWritingTestBed.date(12)), 12)
        XCTAssertEqual(recording.lengthSeconds, InkReplayTestNotebook.recordingSeconds, accuracy: 0.2)
        let audio = InkReplayFile.location(of: recording, vaultRoot: vault, besideFileAt: session.location)
        XCTAssertEqual(audio?.lastPathComponent, "Lecture.m4a")
        XCTAssertEqual(try PDFInkRecordingReader.strokeDates(at: session.location).map(\.count), [2, 0, 1])
    }

    func testAPDFClosedDuringTheRecordingIsNamedInItsFile() async throws {
        let vault = try makeVault()
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await recorded.record(in: window)
        try await testBed.open("Optics.pdf", in: window)
        try XCTUnwrap(window.pdfSession).writeForTest(onPageAt: 1, y: 100, at: 5)
        try await testBed.open("Notes.md", in: window)
        XCTAssertNil(window.pdfSession)
        try await waitUntil("the PDF is saved") {
            try PDFInkRecordingReader.strokeDates(at: vault.appendingPathComponent("Optics.pdf")).map(\.count) == [0, 1, 0]
        }
        try await recorded.stopAndSave(in: window)
        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(try pages(of: "Optics.pdf", in: vault), [1])
    }

    func testAPDFWrittenOnInAnotherWindowIsNamedAndOneOfAnotherVaultIsNot() async throws {
        let vault = try makeVault(), otherVault = try makeVault()
        let windows = try await recorded.makeWindows(on: [vault, vault, otherVault])
        for window in windows.dropFirst() { try await testBed.open("Optics.pdf", in: window) }
        try await recorded.record(in: windows[0])
        for window in windows.dropFirst() { try XCTUnwrap(window.pdfSession).writeForTest(onPageAt: 1, y: 100, at: 5) }
        try await recorded.stopAndSave(in: windows[0])
        XCTAssertNil(windows[0].errorMessage)
        XCTAssertEqual(windows[0].recording.lastCompletedManifest?.writtenPDFPaths, ["Optics.pdf"])
        XCTAssertEqual(try pages(of: "Optics.pdf", in: vault), [1])
        XCTAssertFalse(try XCTUnwrap(windows[1].pdfSession).hasExternalConflict, "The window that has the ink saved it itself.")
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: otherVault.appendingPathComponent("Optics.pdf")), [])
    }

    /// A stroke held into its shape stays ink then: only ink has the date it is replayed by.
    func testWritingIsRecordedInEveryWindowOfTheRecordingsVaultWhileItRuns() async throws {
        let vault = try makeVault(), otherVault = try makeVault()
        let windows = try await recorded.makeWindows(on: [vault, vault, otherVault])
        for window in windows { try await testBed.open("Optics.pdf", in: window) }
        let embed = try await windows[1].embeddedPDFSessions.openSession(at: vault.appendingPathComponent("Optics.pdf"))
        func answers() throws -> [Bool] { try windows.map { window in try XCTUnwrap(window.pdfSession).isWritingRecorded } + [embed.isWritingRecorded] }
        XCTAssertEqual(try answers(), [false, false, false, false])
        try await recorded.record(in: windows[0])
        XCTAssertEqual(try answers(), [true, true, false, true])
        try await recorded.stopAndSave(in: windows[0])
        XCTAssertEqual(try answers(), [false, false, false, false])
    }

    func testAPDFWrittenOnInANotesEmbedIsNamed() async throws {
        let vault = try makeVault()
        let window = try await recorded.makeWindows(on: [vault])[0]
        let session = try await window.embeddedPDFSessions.openSession(at: vault.appendingPathComponent("Optics.pdf"))
        window.embeddedPDFSessions.add(session)
        try await recorded.record(in: window)
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        try await recorded.stopAndSave(in: window)
        XCTAssertNil(window.errorMessage)
        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertEqual(try pages(of: "Optics.pdf", in: vault), [0])
    }

    func testAPDFRenamedDuringTheRecordingIsNamedAndADeletedOneIsPassedOver() async throws {
        let vault = try makeVault(pdfs: ["Course/Optics.pdf", "Course/Scrap.pdf"])
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await recorded.record(in: window)
        for pdf in ["Course/Scrap.pdf", "Course/Optics.pdf"] {
            try await testBed.open(pdf, in: window)
            let session = try XCTUnwrap(window.pdfSession)
            try session.writeForTest(onPageAt: 0, y: 100, at: 5)
            try await session.save()
        }
        try await testBed.open("Notes.md", in: window)
        _ = await window.move(try VaultPath("Course/Optics.pdf"), to: try VaultPath("Course/Waves.pdf"))
        try FileManager.default.removeItem(at: vault.appendingPathComponent("Course/Scrap.pdf"))
        try await recorded.stopAndSave(in: window)
        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(try pages(of: "Course/Waves.pdf", in: vault), [0])
    }

    func testARecordingSavedAtTheSecondTryIsNamedThenAndADiscardedOneNever() async throws {
        let vault = try makeVault()
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await testBed.open("Optics.pdf", in: window)
        let session = try XCTUnwrap(window.pdfSession)

        try await recorded.record(as: "Missing folder/Lecture.m4a", in: window)
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        await window.recording.stopAndSave()
        XCTAssertEqual(window.recording.state, .failed)
        window.recording.discardRecoveredRecording()
        try await session.save()
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: session.location), [])

        try await recorded.record(as: "Missing folder/Lecture.m4a", in: window)
        try session.writeForTest(onPageAt: 1, y: 100, at: 7)
        await window.recording.stopAndSave()
        XCTAssertEqual(window.recording.state, .failed)
        await window.recording.retryPublication(to: vault.appendingPathComponent("Lecture.m4a"))
        await window.recordingDidFinish(at: try XCTUnwrap(window.recording.lastCompletedURL))
        XCTAssertEqual(try pages(of: "Optics.pdf", in: vault), [0, 1], "Both recordings began at the same made-up second.")
    }

    func testAPDFThatCannotBeSavedIsToldAndKeepsItsInk() async throws {
        let vault = try makeVault(pdfs: ["Course/Optics.pdf"])
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await testBed.open("Course/Optics.pdf", in: window)
        let session = try XCTUnwrap(window.pdfSession)
        try await recorded.record(in: window)
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        let folder = vault.appendingPathComponent("Course").path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) } // So the vault can be removed.
        try await recorded.stopAndSave(in: window)
        XCTAssertTrue(try XCTUnwrap(window.errorMessage).contains("Optics.pdf"))
        XCTAssertTrue(session.hasUnsavedChanges)

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        try await session.save()
        try await waitUntil("the recording is named after all") { try self.pages(of: "Course/Optics.pdf", in: vault) == [0] }
    }

    /// Graphite ended while it recorded: the manifest knows the stretches and the PDFs.
    func testARecordingRecoveredAfterACrashIsNamedToo() async throws {
        let vault = try makeVault()
        let window = try await recorded.makeWindows(on: [vault])[0]
        try await testBed.open("Optics.pdf", in: window)
        let session = try XCTUnwrap(window.pdfSession)
        try session.writeForTest(onPageAt: 2, y: 100, at: 40)
        try await session.save()
        let recoveryFolder = try TemporaryVault.make(prefix: "RecordedWritingRecovery", for: self).root
        window.recording.recoveryFolderLocation = { recoveryFolder }
        let media = try recorded.makeSilence(in: recoveryFolder)
        var stretches = RecordingStretches()
        stretches.begin(at: RecordedWritingTestBed.date(0), fileSeconds: 0)
        stretches.begin(at: RecordedWritingTestBed.date(30), fileSeconds: 10)
        try RecordingRecoveryFolder.write(RecordingRecoveryManifest(vaultIdentifier: window.currentVaultIdentifier, destinationPath: "Lecture.m4a", notePath: nil,
                                                                    startedAt: RecordedWritingTestBed.date(0), stretches: stretches, writtenPDFPaths: ["Optics.pdf"]), for: media)
        window.checkForUnfinishedRecordings()
        await window.recover(try XCTUnwrap(window.recordingRecoveryOffers.current))
        XCTAssertNil(window.errorMessage)
        XCTAssertEqual(try pages(of: "Optics.pdf", in: vault), [2])
        let recording = try XCTUnwrap(PDFInkRecordingReader.recordings(at: session.location).first)
        XCTAssertEqual(try XCTUnwrap(recording.seconds(ofWritingAt: RecordedWritingTestBed.date(40))), 20, accuracy: 0.001, "Ten seconds after the pause.")
    }
}
