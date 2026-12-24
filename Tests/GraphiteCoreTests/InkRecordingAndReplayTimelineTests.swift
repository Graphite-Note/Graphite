/**
 * File: InkRecordingAndReplayTimelineTests.swift
 * ----------------------------------------------
 * Layer: Tests
 * Description: A page's record of a recording, when a stroke was written in it, and what a replay shows and draws at a time.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class InkRecordingAndReplayTimelineTests: XCTestCase {
    private let recording = InkRecording(address: "obsidian://open?vault=Studies&file=Optics%2FWeek%203.m4a", start: 700_000_000, lengthSeconds: 60)

    // MARK: The recording

    func testAStrokesDateSaysWhenInTheRecordingItWasWritten() {
        XCTAssertEqual(recording.seconds(ofWritingAt: 700_000_012.5), 12.5)
        XCTAssertEqual(recording.seconds(ofWritingAt: 700_000_000), 0)
        XCTAssertEqual(recording.seconds(ofWritingAt: 700_000_060.0005), 60, "Rounded numbers of a file still count.")
        XCTAssertNil(recording.seconds(ofWritingAt: 699_999_999))
        XCTAssertNil(recording.seconds(ofWritingAt: 700_000_061))
    }

    func testThePagesRecordIsReadBack() throws {
        let text = try XCTUnwrap(recording.spanText)
        XCTAssertEqual(text, "{\"seconds\":60,\"start\":700000000}")
        XCTAssertEqual(InkRecording(address: recording.address, spanText: text), recording)
        XCTAssertEqual(recording.file?.rawValue, "Optics/Week 3.m4a")
        XCTAssertEqual(recording.name, "Week 3")
    }

    func testADamagedRecordIsNoRecording() {
        for text in ["", "{}", "{\"seconds\":-1,\"start\":0}", "{\"seconds\":1}", String(repeating: " ", count: 2_000)] {
            XCTAssertNil(InkRecording(address: recording.address, spanText: text), text)
        }
        XCTAssertNil(InkRecording(address: "", spanText: "{\"seconds\":1,\"start\":0}"))
        XCTAssertNil(InkRecording(address: "https://example.com/a.m4a", start: 0, lengthSeconds: 1).file)
    }

    func testALinkToAMovedRecordingFollowsIt() throws {
        let link = SectionLink(filePath: try VaultPath("Optics/Week 3.m4a"))
        let address = try XCTUnwrap(link.openingURL(inVaultNamed: "Studies")?.absoluteString)
        XCTAssertEqual(address, recording.address)
        let moved = SectionLink.address(address, following: [try VaultPath("Optics/Week 3.m4a"): try VaultPath("Archive/Week 3 (old).m4a")])
        XCTAssertEqual(moved.flatMap { moved in InkRecording(address: moved, start: 0, lengthSeconds: 1).file?.rawValue }, "Archive/Week 3 (old).m4a")
        XCTAssertNil(SectionLink.address(address, following: [try VaultPath("Optics/Week 30.m4a"): try VaultPath("Other.m4a")]))
    }

    // MARK: The timeline

    func testThePageShownIsTheOneWrittenOnLast() {
        let timeline = InkReplayTimeline(strokeDatesByPage: [[700_000_005, 700_000_030], [], [700_000_010, 700_000_020, 600_000_000]], recording: recording)
        XCTAssertEqual(timeline.moments.map(\.seconds), [5, 10, 20, 30], "Writing from outside the recording is none of it.")
        XCTAssertEqual(timeline.pageIndex(at: 0), 0, "Before any writing, the page it goes on.")
        XCTAssertEqual(timeline.pageIndex(at: 5), 0)
        XCTAssertEqual(timeline.pageIndex(at: 25), 2)
        XCTAssertEqual(timeline.pageIndex(at: 59), 0)
        XCTAssertNil(InkReplayTimeline(strokeDatesByPage: [[1], []], recording: recording).pageIndex(at: 5))
    }

    /// Everything written in a pause is at one moment of the recording.
    func testAfterAPauseThePageWrittenOnLastInItIsShown() throws {
        let paused = try XCTUnwrap(InkRecording(address: recording.address, spans: [
            InkRecordingSpan(start: 700_000_000, fileSeconds: 0, lengthSeconds: 10), InkRecordingSpan(start: 700_000_060, fileSeconds: 10, lengthSeconds: 20),
        ]))
        let timeline = InkReplayTimeline(strokeDatesByPage: [[700_000_005, 700_000_050], [], [700_000_020]], recording: paused)
        XCTAssertEqual(timeline.moments.map(\.seconds), [5, 10, 10])
        XCTAssertEqual(timeline.pageIndex(at: 10), 0, "Written on after the third page, though it comes before it.")
    }

    func testStrokesShowFromWhenTheyWereWrittenAndTheOthersThroughout() {
        let times = InkReplayPageTimes(secondsByStroke: [20, nil, 5, 5, 12])
        XCTAssertEqual(times.strokeIndicesInWritingOrder, [2, 3, 4, 0])
        XCTAssertEqual([0, 5, 11.9, 12, 100].map(times.writtenCount(at:)), [0, 2, 2, 3, 4])
        XCTAssertEqual(times.strokeIndices(whenWritten: 0), [1])
        XCTAssertEqual(times.strokeIndices(whenWritten: 3), [1, 2, 3, 4])
        XCTAssertEqual(times.strokeIndices(whenWritten: 4), [0, 1, 2, 3, 4])
    }

    // MARK: What is drawn

    func testNothingIsDrawnWhileNoStrokeComesAndOnlyTheNewOnesWhenTheyDo() {
        XCTAssertEqual(InkReplayPageStep(shownCount: 5, wantedCount: 5, addedPictureCount: 3), .nothing)
        XCTAssertEqual(InkReplayPageStep(shownCount: 5, wantedCount: 7, addedPictureCount: 3), .add(5..<7))
        XCTAssertEqual(InkReplayPageStep(shownCount: 5, wantedCount: 4, addedPictureCount: 0), .drawWhole, "The time went back.")
        XCTAssertEqual(InkReplayPageStep(shownCount: 0, wantedCount: 500, addedPictureCount: 0), .drawWhole, "Much at once, as after a seek.")
        XCTAssertEqual(InkReplayPageStep(shownCount: 5, wantedCount: 6, addedPictureCount: InkReplayPageStep.maximumAddedPictures), .drawWhole,
                       "The small pictures over a page stay few.")
    }
}
