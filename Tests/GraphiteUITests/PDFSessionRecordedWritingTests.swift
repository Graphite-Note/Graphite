/**
 * File: PDFSessionRecordedWritingTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: An open PDF whose pages are given the recording their ink was written during: not a step of its history,
 *              never at the cost of ink, and again after a save that failed. The PDFs and recordings are made up.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import PDFKit
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class PDFSessionRecordedWritingTests: XCTestCase {
    private static let recording = InkRecording(address: "obsidian://open?vault=Studies&file=Lecture.m4a", start: InkReplayTestNotebook.recordingStart,
                                                lengthSeconds: InkReplayTestNotebook.recordingSeconds)

    private func openedBlankPDF(clock: any ApplicationClock = ManualClock()) async throws -> PDFSession {
        let vault = try TemporaryVault.make(prefix: "RecordedWriting", for: self)
        let location = vault.location(of: "Optics.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3).write(to: location)
        return try await PDFSession.open(location, clock: clock)
    }

    func testThePagesWrittenOnNameTheRecordingWithoutAStepOfTheHistory() async throws {
        let session = try await openedBlankPDF()
        // Each stroke is a step, though no turn of the run loop is between them; an edit that registered one outside would raise.
        session.undoManager.groupsByEvent = false
        for (pageIndex, seconds) in [(0, 5), (2, 12), (1, nil)] as [(Int, Double?)] {
            session.undoManager.beginUndoGrouping()
            try session.writeForTest(onPageAt: pageIndex, y: 100, at: seconds)
            session.undoManager.endUndoGrouping()
        }
        let versionBefore = session.recordedWriting.version

        try await session.linkWriting(to: Self.recording)

        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertEqual(try RecordedPages.naming(Self.recording.address, in: session.location), [0, 2], "The second page has only writing from another day.")
        XCTAssertNotEqual(session.recordedWriting.version, versionBefore, "What offers the replay looks again.")
        let replay = InkReplayModel(clock: ManualClock())
        await replay.findRecordings(in: session)
        XCTAssertEqual(replay.recordings, [Self.recording])

        // Undo takes back the writing, last first, and nothing in between.
        session.undoManager.undo()
        session.undoManager.undo()
        session.undoManager.undo()
        XCTAssertFalse(session.undoManager.canUndo)
        try await session.save()
        XCTAssertEqual(try PDFInkRecordingReader.strokeDates(at: session.location), [[], [], []])
        session.undoManager.redo()
        try await session.save()
        XCTAssertEqual(try PDFInkRecordingReader.strokeDates(at: session.location).map(\.count), [1, 0, 0])
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: session.location), [Self.recording])
    }

    func testAPageMovedBeforeTheSaveNamesTheRecordingWhereItIsNow() async throws {
        let session = try await openedBlankPDF()
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        try session.movePage(from: 0, to: 2)
        try await session.linkWriting(to: Self.recording)
        XCTAssertEqual(try RecordedPages.naming(Self.recording.address, in: session.location), [2])
        try await session.linkWriting(to: Self.recording)
        let page = try XCTUnwrap(PDFDocument(url: session.location)?.page(at: 2))
        XCTAssertEqual(page.annotations.filter { annotation in PDFPageManager.inkRecording(of: annotation) != nil }.count, 1, "Once, however often it is asked for.")
    }

    func testWritingTakenBackNamesNothing() async throws {
        let session = try await openedBlankPDF()
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        session.undoManager.undo()
        try await session.linkWriting(to: Self.recording)
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: session.location), [])
        XCTAssertFalse(session.hasUnsavedChanges)
    }

    /// The PDF's folder takes no file for a while, as a full disk or one that was removed.
    func testARecordingWaitsForTheSaveThatSucceeds() async throws {
        let session = try await openedBlankPDF()
        let folder = session.location.deletingLastPathComponent()
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) } // So the folder can be removed.
        do {
            try await session.linkWriting(to: Self.recording)
            XCTFail("The folder took a file.")
        } catch {}
        XCTAssertTrue(session.hasUnsavedChanges, "The ink is still here.")
        XCTAssertEqual(PDFInkRecordingReader.recordings(at: session.location), [])

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try await session.save()
        try await waitUntil("the waiting recording is named") {
            PDFInkRecordingReader.recordings(at: session.location) == [Self.recording] && !session.hasUnsavedChanges
        }
        XCTAssertEqual(try PDFInkRecordingReader.strokeDates(at: session.location).map(\.count), [1, 0, 0])
    }

    /// Two recordings are saved shortly after each other.
    func testTwoRecordingsAtOnceAreBothNamed() async throws {
        let session = try await openedBlankPDF()
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        try session.writeForTest(onPageAt: 1, y: 100, at: 90)
        let later = InkRecording(address: "obsidian://open?vault=Studies&file=Questions.m4a", start: InkReplayTestNotebook.recordingStart + 80, lengthSeconds: 30)
        async let first: Void = session.linkWriting(to: Self.recording)
        async let second: Void = session.linkWriting(to: later)
        _ = try await (first, second)
        XCTAssertEqual(try RecordedPages.naming(Self.recording.address, in: session.location), [0])
        XCTAssertEqual(try RecordedPages.naming(later.address, in: session.location), [1])
    }

    func testOnlyInkThatIsAddedCountsAsWriting() async throws {
        let session = try await openedBlankPDF()
        var written: [URL] = []
        session.recordedWriting.follower = PDFWritingFollower(inkWasWritten: { location in written.append(location) }, isRecorded: { _ in false })
        try session.apply(.rotate(page: 1, clockwise: true))
        XCTAssertEqual(written, [])
        try session.writeForTest(onPageAt: 0, y: 100, at: 5)
        XCTAssertEqual(written, [session.location])
    }
}

/// Which pages of a file name a recording.
enum RecordedPages {
    static func naming(_ address: String, in location: URL) throws -> [Int] {
        let document = try XCTUnwrap(PDFDocument(url: location))
        return (0..<document.pageCount).filter { pageIndex in
            document.page(at: pageIndex)?.annotations.contains { annotation in PDFPageManager.inkRecording(of: annotation)?.address == address } == true
        }
    }
}

extension PDFSession {
    /// A stroke of the made-up recording's time `seconds`, or from before it, as the pointer or the Pencil writes one.
    func writeForTest(onPageAt pageIndex: Int, y: Double, at seconds: Double?) throws {
        let page = try XCTUnwrap(document.page(at: pageIndex))
        _ = try addPointerStroke(InkReplayTestNotebook.stroke(y: y, at: seconds), on: page, to: try pointerInk(on: page, cached: nil))
    }
}
