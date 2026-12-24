/**
 * File: ImportedWritingTimeTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: When imported writing was made: read from a made-up note, kept by its strokes, and the stretch of the clock each recording is given.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import Foundation
import XCTest
@testable import NotebookImport

final class ImportedWritingTimeTests: XCTestCase {
    private let importDate = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func recording(_ name: String, seconds: Double?, startingAt start: Double? = nil) -> ImportedRecording {
        ImportedRecording(file: ImportedSourceFile(path: .fixture("Recordings/\(name).m4a")), name: name, durationSeconds: seconds,
                          startDate: start.map(Date.init(timeIntervalSinceReferenceDate:)))
    }

    private func spans(of recordings: [ImportedRecording], writingTimes: [ImportedTimedElement: ImportedWritingTime] = [:]) -> [ImportedRecordingSpan] {
        ImportedRecordingSpan.spans(of: ImportedRecordingsPlan(recordings: recordings, writingTimes: writingTimes, report: []), before: importDate)
    }

    // MARK: From a note's file to its strokes

    func testACurveWrittenDuringARecordingKeepsItsTimeAndTheOthersHaveNone() throws {
        var builder = NotabilityNoteBuilder()
        builder.curves = [.pen([(10, 10), (20, 15), (30, 20), (40, 25)], uuidByte: 1), .pen([(10, 60), (20, 65), (30, 70), (40, 75)], uuidByte: 2)]
        builder.recordingsLibraryXML = NotabilityNoteBuilder.recordingsLibraryXML([
            (key: "1", identifier: 1, filePath: "Lecture.m4a", durationSeconds: 60, name: "Lecture")
        ]).replacingOccurrences(of: "<key>name</key>", with: "<key>createddate</key><date>2026-10-05T08:15:00Z</date><key>name</key>")
        builder.playbackEvents = [SyntheticNotabilityPlaybackEvent(curveUUID: [UInt8](repeating: 2, count: 16), secondsFromRecordingStart: 12.5,
                                                                   recordingIdentifier: 1, durationSeconds: 0.75)]
        let reader = try NotabilityNoteReader(archiveBytes: builder.noteArchiveBytes(), limits: .standard)
        let recordings = NotabilityRecordingPlanner.plan(reader.note)
        XCTAssertEqual(recordings.recordings.first?.startDate, ISO8601DateFormatter().date(from: "2026-10-05T08:15:00Z"))

        let outcome = NotabilityPagePlanner.plan(try reader.page(number: 1), note: reader.note, writingTimes: recordings.writingTimes)
        guard case .planned(let page) = outcome else { return XCTFail("The page was left out: \(outcome)") }
        XCTAssertEqual(page.strokes.map(\.writingTime), [nil, ImportedWritingTime(recordingIndex: 0, secondsFromRecordingStart: 12.5, durationSeconds: 0.75)])
    }

    // MARK: The recordings' places on the clock

    func testARecordingWithADateIsWhereItWasMade() {
        XCTAssertEqual(spans(of: [recording("Lecture", seconds: 60, startingAt: 700_000_000)]),
                       [ImportedRecordingSpan(start: Date(timeIntervalSinceReferenceDate: 700_000_000), lengthSeconds: 60)])
    }

    func testRecordingsWithoutADateComeOneAfterTheOtherBeforeTheImport() {
        let spans = spans(of: [recording("One", seconds: 60), recording("Two", seconds: 30)])
        XCTAssertEqual(spans.map(\.lengthSeconds), [60, 30])
        XCTAssertEqual(spans[1].start.addingTimeInterval(30 + ImportedRecordingSpan.gapSeconds), importDate)
        XCTAssertEqual(spans[0].start.addingTimeInterval(60 + ImportedRecordingSpan.gapSeconds), spans[1].start)
    }

    func testNoTwoRecordingsMeetWhateverTheirDatesSay() {
        let spans = spans(of: [recording("A", seconds: 100, startingAt: 700_000_000), recording("B", seconds: 50, startingAt: 700_000_010),
                               recording("After the import", seconds: 10, startingAt: 900_000_000), recording("Undated", seconds: 5)])
        let inOrder = spans.sorted { first, second in first.start < second.start }
        for (earlier, later) in zip(inOrder, inOrder.dropFirst()) {
            XCTAssertLessThan(earlier.start.addingTimeInterval(earlier.lengthSeconds), later.start)
        }
        XCTAssertLessThan(inOrder[3].start.addingTimeInterval(inOrder[3].lengthSeconds), importDate)
        XCTAssertEqual(spans[1].start, Date(timeIntervalSinceReferenceDate: 700_000_010), "The later of two that met stays where it was made.")
    }

    func testWritingPastARecordingsKnownEndIsStillInIt() {
        let late = ImportedWritingTime(recordingIndex: 0, secondsFromRecordingStart: 12, durationSeconds: nil)
        XCTAssertEqual(spans(of: [recording("Unknown length", seconds: nil)], writingTimes: [.curve(0): late]).map(\.lengthSeconds), [12])
        XCTAssertEqual(spans(of: [recording("Shorter", seconds: 10)], writingTimes: [.curve(0): late]).map(\.lengthSeconds), [12])
    }

    func testADamagedTimeIsNoTime() {
        XCTAssertNil(ImportedWritingTime.reading(recordingIndex: 0, secondsFromRecordingStart: .nan, durationSeconds: 1))
        XCTAssertNil(ImportedWritingTime.reading(recordingIndex: 0, secondsFromRecordingStart: -1, durationSeconds: 1))
        XCTAssertEqual(ImportedWritingTime.reading(recordingIndex: 0, secondsFromRecordingStart: 1, durationSeconds: -.infinity)?.durationSeconds, nil)
    }
}
