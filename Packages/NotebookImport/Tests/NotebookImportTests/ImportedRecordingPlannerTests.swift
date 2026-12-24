import Foundation
import XCTest
@testable import NotebookImport

/// Both notebooks' recordings planned as `.m4a` files: their files, names and durations, and the report of what is
/// left out (recordings without a file, and the times of writing during one of those).
final class ImportedRecordingPlannerTests: XCTestCase {
    private static func timing(_ element: String, at seconds: Double) -> GoodnotesRecording.ElementTiming {
        GoodnotesRecording.ElementTiming(elementIdentifier: element, secondsFromStart: seconds, pageIdentifier: "page")
    }

    func testGoodnotesRecordingsAreNumberedInOrderAndOneWithoutAudioIsCounted() {
        let recordings = [
            GoodnotesRecording(identifier: "first", audio: Self.attachment("AUDIO-1"), durationSeconds: 47.2, elementTimings: [Self.timing("a", at: 1.5), Self.timing("damaged", at: -.infinity)]),
            GoodnotesRecording(identifier: "lost", audio: nil, durationSeconds: 3, elementTimings: [Self.timing("b", at: 1)]),
            GoodnotesRecording(identifier: "third", audio: Self.attachment("AUDIO-3"), durationSeconds: 9, elementTimings: [Self.timing("c", at: 8)])
        ]
        let plan = GoodnotesRecordingPlanner.plan(recordings)
        XCTAssertEqual(plan.recordings, [
            ImportedRecording(file: ImportedSourceFile(path: .fixture("attachments/AUDIO-1")), name: "Recording 1", durationSeconds: 47.2),
            ImportedRecording(file: ImportedSourceFile(path: .fixture("attachments/AUDIO-3")), name: "Recording 3", durationSeconds: 9)
        ])
        XCTAssertEqual(plan.writingTimes, [
            .element("a"): ImportedWritingTime(recordingIndex: 0, secondsFromRecordingStart: 1.5, durationSeconds: nil),
            .element("c"): ImportedWritingTime(recordingIndex: 1, secondsFromRecordingStart: 8, durationSeconds: nil)
        ], "Times count from the recordings the plan keeps.")
        XCTAssertEqual(plan.report, [.recordingFilesMissing(count: 1), .recordingTimingNotKept(timedElementCount: 2)])
    }

    func testNotabilityRecordingsKeepTheirLibraryNamesAsSafeFileNames() {
        let recordings = [
            NotabilityRecording(identifier: 1, file: .fixture("Recordings/Recording 1.m4a"), durationSeconds: 18.9, name: "Recording 1"),
            NotabilityRecording(identifier: 2, file: .fixture("Recordings/Lecture.m4a"), durationSeconds: nil, name: " ..Week 3/4: optics\n"),
            NotabilityRecording(identifier: 3, file: .fixture("Recordings/Unnamed.m4a"), durationSeconds: 2, name: nil),
            NotabilityRecording(identifier: 4, file: nil, durationSeconds: 5, name: "Unsafe path")
        ]
        func event(_ curveIndex: Int?, recording: Int, at seconds: Double) -> NotabilityPlaybackEvent {
            NotabilityPlaybackEvent(curveIndex: curveIndex, curveUUID: UUID(), recordingIdentifier: recording, secondsFromRecordingStart: seconds,
                                    durationSeconds: 0.5)
        }
        let events = [event(0, recording: 1, at: 10.8), event(4, recording: 3, at: 1), event(5, recording: 4, at: 2), event(nil, recording: 1, at: 3)]
        let plan = NotabilityRecordingPlanner.plan(Self.note(recordings: recordings, playbackEvents: events))
        XCTAssertEqual(plan.recordings.map(\.name), ["Recording 1", "Week 3-4- optics-", "Recording 3"])
        XCTAssertEqual(plan.recordings.map(\.file.pathInSource), ["Recordings/Recording 1.m4a", "Recordings/Lecture.m4a", "Recordings/Unnamed.m4a"])
        XCTAssertEqual(plan.recordings.map(\.durationSeconds), [18.9, nil, 2])
        XCTAssertEqual(plan.writingTimes, [
            .curve(0): ImportedWritingTime(recordingIndex: 0, secondsFromRecordingStart: 10.8, durationSeconds: 0.5),
            .curve(4): ImportedWritingTime(recordingIndex: 2, secondsFromRecordingStart: 1, durationSeconds: 0.5)
        ])
        XCTAssertEqual(plan.report, [.recordingFilesMissing(count: 1), .recordingTimingNotKept(timedElementCount: 1)],
                       "The writing of the recording without a file; a curve erased since is not on any page.")
    }

    func testANotebookWithoutRecordingsHasAnEmptyPlan() {
        XCTAssertEqual(GoodnotesRecordingPlanner.plan([]), ImportedRecordingsPlan(recordings: [], report: []))
        XCTAssertEqual(NotabilityRecordingPlanner.plan(Self.note(recordings: [], playbackEvents: [])), ImportedRecordingsPlan(recordings: [], report: []))
    }

    func testANameWithNothingSafeLeftFallsBack() {
        XCTAssertEqual(ImportedRecording.fileName(from: " ... ", fallback: "Recording 2"), "Recording 2")
        XCTAssertEqual(ImportedRecording.fileName(from: "", fallback: "Recording 2"), "Recording 2")
        XCTAssertEqual(ImportedRecording.fileName(from: "Cours 10", fallback: "Recording 2"), "Cours 10")
    }

    private static func attachment(_ fileIdentifier: String) -> GoodnotesAttachment {
        GoodnotesAttachment(identifier: "attachment-" + fileIdentifier, file: .fixture("attachments/" + fileIdentifier), byteCount: nil, pdfPageCount: nil)
    }

    private static func note(recordings: [NotabilityRecording], playbackEvents: [NotabilityPlaybackEvent]) -> NotabilityNote {
        let paper = NotabilityPaper(identifier: .legacyWhite, size: .letter, orientation: .portrait,
                                    sizingBehaviour: .lockedWidth(width: 572, device: "iPad"), lineStyle: .noLines)
        return NotabilityNote(name: nil, sessionFormatVersion: 9, applicationVersion: nil, paper: paper, reflowState: .locked(pageWidth: 572, device: nil),
                              pageGeometry: NotabilityPageGeometry(pageWidthInUnits: 572, paper: paper), shapes: [], pictures: [],
                              typedText: NotabilityTypedText(text: "", runs: []), importedPDFPages: [], recordings: recordings,
                              playbackEvents: playbackEvents)
    }
}
