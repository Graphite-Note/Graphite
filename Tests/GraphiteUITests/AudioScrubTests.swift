/**
 * File: AudioScrubTests.swift
 * ---------------------------
 * Layer: Tests
 * Description: Where a sideways drag along a recording's position bar puts its position, and the ends it can reach.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 30/12/2026
 */

import XCTest
@testable import GraphiteUI

final class AudioScrubTests: XCTestCase {
    func testADragMovesOnFromWhereTheBarWasTakenAndStopsAtEitherEnd() {
        XCTAssertEqual(AudioScrub.seconds(from: 30, travel: 50, width: 200, duration: 120), 60, accuracy: 0.001)
        XCTAssertEqual(AudioScrub.seconds(from: 30, travel: -25, width: 200, duration: 120), 15, accuracy: 0.001)
        XCTAssertEqual(AudioScrub.seconds(from: 30, travel: -500, width: 200, duration: 120), 0)
        XCTAssertEqual(AudioScrub.seconds(from: 30, travel: 500, width: 200, duration: 120), 120)
        XCTAssertEqual(AudioScrub.seconds(from: 30, travel: 10, width: 0, duration: 120), 0, "A bar not laid out yet.")
        XCTAssertEqual(AudioScrub.seconds(from: 0, travel: 10, width: 200, duration: 0), 0, "A length not known yet.")
    }

    func testOnlyTheTwoEndsAreTicked() {
        XCTAssertEqual(AudioScrub.end(at: 0, duration: 120), .start)
        XCTAssertEqual(AudioScrub.end(at: 120, duration: 120), .finish)
        XCTAssertNil(AudioScrub.end(at: 60, duration: 120))
        XCTAssertNil(AudioScrub.end(at: 0, duration: 0))
    }
}
