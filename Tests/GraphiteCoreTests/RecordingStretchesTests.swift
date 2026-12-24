/**
 * File: RecordingStretchesTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: The stretches of the clock a recording with pauses takes, and what a page keeps of them.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation
import XCTest
import GraphiteTestSupport
@testable import GraphiteCore

final class RecordingStretchesTests: XCTestCase {
    private static let address = "obsidian://open?vault=Studies&file=Lecture.m4a"
    private static let start = 700_000_000.0

    private static func date(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: start + seconds) }

    /// Ten seconds recorded, fifty of a pause, twenty recorded.
    private static func paused() -> RecordingStretches {
        var stretches = RecordingStretches()
        stretches.begin(at: date(0), fileSeconds: 0)
        stretches.end(at: date(10), fileSeconds: 10)
        stretches.begin(at: date(60), fileSeconds: 10)
        stretches.end(at: date(80), fileSeconds: 30)
        return stretches
    }

    func testWritingAfterAPauseIsAtItsPlaceInTheFile() throws {
        let recording = try XCTUnwrap(Self.paused().inkRecording(address: Self.address, lengthSeconds: 30))
        XCTAssertEqual(recording.spans, [InkRecordingSpan(start: Self.start, fileSeconds: 0, lengthSeconds: 10),
                                         InkRecordingSpan(start: Self.start + 60, fileSeconds: 10, lengthSeconds: 20)])
        XCTAssertEqual(recording.start, Self.start)
        XCTAssertEqual(recording.lengthSeconds, 30)
        XCTAssertEqual([4, 60, 65, 80].map { seconds in recording.seconds(ofWritingAt: Self.date(seconds)) }, [4, 10, 15, 30])
        XCTAssertEqual(recording.seconds(ofWritingAt: Self.date(35)), 10, "Written in the pause: after what was said before it, before what came next.")
        XCTAssertNil(recording.seconds(ofWritingAt: Self.date(-1)))
        XCTAssertNil(recording.seconds(ofWritingAt: Self.date(81)))
    }

    func testARecordingWithoutAPauseIsWrittenAsBefore() throws {
        var stretches = RecordingStretches()
        stretches.begin(at: Self.date(0), fileSeconds: 0)
        stretches.end(at: Self.date(60), fileSeconds: 60)
        let recording = try XCTUnwrap(stretches.inkRecording(address: Self.address, lengthSeconds: 60))
        XCTAssertEqual(recording, InkRecording(address: Self.address, start: Self.start, lengthSeconds: 60))
        XCTAssertEqual(recording.spanText, "{\"seconds\":60,\"start\":700000000}")
    }

    func testAPausedRecordingIsReadBackAndAnOlderGraphiteReadsItsFirstNumbers() throws {
        let recording = try XCTUnwrap(Self.paused().inkRecording(address: Self.address, lengthSeconds: 30))
        let text = try XCTUnwrap(recording.spanText)
        XCTAssertEqual(text, "{\"seconds\":30,\"spans\":[{\"at\":0,\"seconds\":10,\"start\":700000000},{\"at\":10,\"seconds\":20,\"start\":700000060}],"
            + "\"start\":700000000}")
        XCTAssertEqual(InkRecording(address: Self.address, spanText: text), recording)
    }

    func testDamagedStretchesAreNoRecording() {
        for spans in ["[]", "[{\"at\":0,\"seconds\":-1,\"start\":1}]", "[{\"at\":-2,\"seconds\":1,\"start\":1}]", "[{\"at\":0}]",
                      "[{\"at\":5,\"seconds\":1,\"start\":1},{\"at\":2,\"seconds\":1,\"start\":9}]"] {
            XCTAssertNil(InkRecording(address: Self.address, spanText: "{\"seconds\":30,\"spans\":\(spans),\"start\":1}"), spans)
        }
    }

    // MARK: While it is recorded

    /// The microphone delivers its first sound a moment after it is asked to.
    func testAStretchBeginsWhenItsFirstSoundCame() {
        var stretches = RecordingStretches()
        stretches.begin(at: Self.date(0), fileSeconds: 0)
        stretches.end(at: Self.date(10), fileSeconds: 9.6)
        XCTAssertEqual(stretches.stretches[0].start, Self.start + 0.4, accuracy: 0.000_01)
        XCTAssertEqual(stretches.stretches[0].fileSeconds, 0)
    }

    /// A call is told of late: the recorder had stopped five seconds before, which is no delay of its start.
    func testAnInterruptionToldLateDoesNotMoveTheStretch() {
        var stretches = RecordingStretches()
        stretches.begin(at: Self.date(0), fileSeconds: 0)
        stretches.end(at: Self.date(30), fileSeconds: 25)
        XCTAssertEqual(stretches.stretches, [RecordingStretch(start: Self.start, fileSeconds: 0)])
    }

    func testAMomentAlreadyRecordedBelongsToTheFirstStretch() {
        var stretches = RecordingStretches()
        stretches.begin(at: Self.date(0.25), fileSeconds: 0.25)
        XCTAssertEqual(stretches.stretches, [RecordingStretch(start: Self.start, fileSeconds: 0)])
    }

    func testAStretchInWhichNothingWasRecordedIsNone() {
        var stretches = Self.paused()
        stretches.begin(at: Self.date(90), fileSeconds: 30)
        stretches.end(at: Self.date(90), fileSeconds: 30)
        stretches.begin(at: Self.date(200), fileSeconds: 30)
        XCTAssertEqual(stretches.stretches.map(\.start), [Self.start, Self.start + 60, Self.start + 200])
    }

    /// Graphite ended while it recorded: the last stretch lasts until the end of what was written.
    func testARecordingNeverStoppedLastsUntilItsFileEnds() throws {
        var stretches = RecordingStretches()
        stretches.begin(at: Self.date(0), fileSeconds: 0)
        let recording = try XCTUnwrap(stretches.inkRecording(address: Self.address, lengthSeconds: 45))
        XCTAssertEqual(recording.seconds(ofWritingAt: Self.date(44)), 44)
        XCTAssertNil(recording.seconds(ofWritingAt: Self.date(46)))
        XCTAssertNil(stretches.inkRecording(address: Self.address, lengthSeconds: 0))
        XCTAssertNil(RecordingStretches().inkRecording(address: Self.address, lengthSeconds: 45))
    }

    func testAPageKeepsABoundedNumberOfStretchesTheLongestOnes() throws {
        var stretches = RecordingStretches()
        let count = RecordingStretches.maximumSpanCount + 20
        var fileSeconds = 0.0
        for index in 0..<count {
            let length = index < 20 ? 0.5 : 5.0
            stretches.begin(at: Self.date(Double(index) * 100), fileSeconds: fileSeconds)
            fileSeconds += length
            stretches.end(at: Self.date(Double(index) * 100 + length), fileSeconds: fileSeconds)
        }
        let recording = try XCTUnwrap(stretches.inkRecording(address: Self.address, lengthSeconds: fileSeconds))
        XCTAssertEqual(recording.spans.count, RecordingStretches.maximumSpanCount)
        XCTAssertEqual(recording.spans.first?.fileSeconds, 10, "The short ones went.")
        XCTAssertEqual(InkRecording(address: Self.address, spanText: try XCTUnwrap(recording.spanText)), recording, "What is written is read back.")
    }

    // MARK: The recovery manifest

    func testAManifestKeepsFractionsOfASecondAndOneFromBeforeIsStillRead() throws {
        let folder = try TemporaryVault.make(prefix: "RecordingStretches", for: self).root
        let media = folder.appendingPathComponent("recording.caf")
        var stretches = RecordingStretches()
        stretches.begin(at: Self.date(0.375), fileSeconds: 0)
        let manifest = RecordingRecoveryManifest(vaultIdentifier: nil, destinationPath: "Lecture.m4a", notePath: nil, startedAt: Self.date(0),
                                                 stretches: stretches, writtenPDFPaths: ["Optics.pdf"])
        try RecordingRecoveryFolder.write(manifest, for: media)
        XCTAssertEqual(RecordingRecoveryFolder.manifest(for: media), manifest)

        try Data("{\"destinationPath\":\"Lecture.m4a\",\"startedAt\":\"2026-12-23T10:00:00Z\"}".utf8)
            .write(to: RecordingRecoveryFolder.manifestLocation(for: media))
        let earlier = try XCTUnwrap(RecordingRecoveryFolder.manifest(for: media))
        XCTAssertNil(earlier.stretches)
        XCTAssertNil(earlier.writtenPDFPaths)
    }

    /// The manifest is written again away from the main actor, which can be after the recording was saved.
    func testAManifestIsNotLeftBehindForARecordingThatIsGone() throws {
        let folder = try TemporaryVault.make(prefix: "RecordingStretches", for: self).root
        let manifest = RecordingRecoveryManifest(vaultIdentifier: nil, destinationPath: "Lecture.m4a", notePath: nil, startedAt: Self.date(0))
        try RecordingRecoveryFolder.rewrite(manifest, for: folder.appendingPathComponent("recording.caf"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }
}
