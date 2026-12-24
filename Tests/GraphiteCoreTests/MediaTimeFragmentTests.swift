/**
 * File: MediaTimeFragmentTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The time a link to a recording names is read in every form Obsidian and web pages write, and nothing else is one.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MediaTimeFragmentTests: XCTestCase {
    func testTheFormsOfATime() {
        XCTAssertEqual(MediaTimeFragment(fragment: "t=83")?.seconds, 83)
        XCTAssertEqual(MediaTimeFragment(fragment: "t=83.9")?.seconds, 83)
        XCTAssertEqual(MediaTimeFragment(fragment: "T=0")?.seconds, 0)
        XCTAssertEqual(MediaTimeFragment(fragment: "t=1:23")?.seconds, 83)
        XCTAssertEqual(MediaTimeFragment(fragment: "t=1:02:03")?.seconds, 3_723)
        XCTAssertEqual(MediaTimeFragment(fragment: "t=83,90")?.seconds, 83, "A span starts at its first time.")
        XCTAssertEqual(MediaTimeFragment(fragment: "t=npt:83")?.seconds, 83)
    }

    func testAnythingElseIsNoTime() {
        for fragment in ["", "t=", "t=,90", "t=abc", "t=-5", "t=1:2:3:4", "t=1::3", "t=nan", "t=inf", "Time", "page=3", "^t=83", "t =83"] {
            XCTAssertNil(MediaTimeFragment(fragment: fragment), fragment)
        }
    }

    func testATimeIsWrittenAsALinkAndAsAClock() {
        XCTAssertEqual(MediaTimeFragment(seconds: 83.96).text, "t=83", "Cut, so the link never starts after the words.")
        XCTAssertEqual(MediaTimeFragment(seconds: 0).clockText, "0:00")
        XCTAssertEqual(MediaTimeFragment(seconds: 83).clockText, "1:23")
        XCTAssertEqual(MediaTimeFragment(seconds: 3_599).clockText, "59:59")
        XCTAssertEqual(MediaTimeFragment(seconds: 7_203).clockText, "2:00:03")
        XCTAssertEqual(MediaTimeFragment(seconds: -4).seconds, 0)
        XCTAssertEqual(MediaTimeFragment(seconds: .nan).seconds, 0)
        XCTAssertEqual(MediaTimeFragment(fragment: "t=1e300")?.seconds, 1_000_000_000, "A time no player can hold is cut.")
    }
}
