/**
 * File: VideoOffloadPolicyTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: Which downloaded videos the device's Offload Watched Videos makes due (#362): after the delay since the
 *              last download or play, never a video kept downloaded or open in a player, and a video seen for the first
 *              time counted from that pass.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 08/12/2026
 */

import XCTest
import GraphiteCore

final class VideoOffloadPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAVideoIsDueOnceTheDelayHasPassedSinceItWasLastDownloadedOrPlayed() {
        let dates = ["Old.mp4": now.addingTimeInterval(-25 * 60 * 60), "Recent.mp4": now.addingTimeInterval(-2 * 60 * 60)]
        let decision = VideoOffloadPolicy.decide(downloaded: ["Old.mp4", "Recent.mp4"], kept: [], open: [], lastUseDates: dates,
                                                 delay: .afterOneDay, now: now)
        XCTAssertEqual(decision.due, ["Old.mp4"])
        XCTAssertEqual(decision.lastUseDates, ["Recent.mp4": dates["Recent.mp4"]], "An offloaded video is forgotten; one still here keeps its date")

        let hourly = VideoOffloadPolicy.decide(downloaded: ["Old.mp4", "Recent.mp4"], kept: [], open: [], lastUseDates: dates,
                                               delay: .afterOneHour, now: now)
        XCTAssertEqual(hourly.due, ["Old.mp4", "Recent.mp4"])
    }

    func testKeptDownloadedAndOpenVideosAreNeverDueAndNeverIsNeverDue() {
        let longAgo = now.addingTimeInterval(-30 * 24 * 60 * 60)
        let dates = ["Kept.mp4": longAgo, "Playing.mp4": longAgo, "Other.mp4": longAgo]
        let decision = VideoOffloadPolicy.decide(downloaded: ["Kept.mp4", "Playing.mp4", "Other.mp4"], kept: ["Kept.mp4"], open: ["Playing.mp4"],
                                                 lastUseDates: dates, delay: .afterOneWeek, now: now)
        XCTAssertEqual(decision.due, ["Other.mp4"])
        XCTAssertEqual(Set(decision.lastUseDates.keys), ["Kept.mp4", "Playing.mp4"])

        let never = VideoOffloadPolicy.decide(downloaded: ["Other.mp4"], kept: [], open: [], lastUseDates: dates, delay: .never, now: now)
        XCTAssertEqual(never.due, [])
        XCTAssertEqual(never.lastUseDates, ["Other.mp4": longAgo])
    }

    func testAVideoSeenForTheFirstTimeCountsFromNowExceptWhenOffloadedAsItsNoteCloses() {
        let decision = VideoOffloadPolicy.decide(downloaded: ["Synced by iCloud.mp4"], kept: [], open: [], lastUseDates: ["Gone.mp4": now],
                                                 delay: .afterOneHour, now: now)
        XCTAssertEqual(decision.due, [], "Downloaded without Graphite knowing when: the hour starts now")
        XCTAssertEqual(decision.lastUseDates, ["Synced by iCloud.mp4": now], "A video no longer downloaded is forgotten")

        let whenNoteCloses = VideoOffloadPolicy.decide(downloaded: ["Synced by iCloud.mp4", "Playing.mp4"], kept: [], open: ["Playing.mp4"],
                                                       lastUseDates: [:], delay: .whenNoteCloses, now: now)
        XCTAssertEqual(whenNoteCloses.due, ["Synced by iCloud.mp4"], "As the vault setting of 7 December did when the vault opened")
    }
}
