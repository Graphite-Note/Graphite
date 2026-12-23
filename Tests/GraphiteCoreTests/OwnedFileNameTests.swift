/**
 * File: OwnedFileNameTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Tests the name of a file named after the one it belongs to, and how it is shortened to what a file name
 *              may hold.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */
import XCTest
@testable import GraphiteCore

final class OwnedFileNameTests: XCTestCase {
    private func stem(_ ownerStem: String, _ name: String) -> String {
        FileNameRules.ownedFileStem(ownerStem: ownerStem, separator: " - ", name: name)
    }

    func testNamesThatFitAreKeptWhole() {
        XCTAssertEqual(stem("Lecture 3", "Recording 1"), "Lecture 3 - Recording 1")
        let longestOwner = String(repeating: "a", count: 239 - " - Recording 1".utf8.count)
        XCTAssertEqual(stem(longestOwner, "Recording 1"), longestOwner + " - Recording 1")
    }

    func testAShortNameStaysWholeAfterALongOwner() {
        XCTAssertEqual(stem(String(repeating: "a", count: 230), "Recording 1"), String(repeating: "a", count: 225) + " - Recording 1")
    }

    func testALongNameIsShortenedBeforeItsOwner() {
        XCTAssertEqual(stem("Lecture 3", String(repeating: "b", count: 300)), "Lecture 3 - " + String(repeating: "b", count: 227))
    }

    func testTwoLongNamesShareTheRoomAndKeepWholeCharacters() {
        // Four bytes, and a family of eighteen bytes that is one character.
        let owner = String(repeating: "\u{1D11E}", count: 60), name = String(repeating: "👨‍👩‍👧", count: 20)
        let shortened = stem(owner, name)
        XCTAssertLessThanOrEqual(shortened.utf8.count, 239)
        let parts = shortened.components(separatedBy: " - ")
        XCTAssertEqual(parts.count, 2)
        XCTAssertTrue(owner.hasPrefix(parts[0]) && parts[0].count == 32, "\(parts[0].count)")
        XCTAssertEqual(parts[1], String(repeating: "👨‍👩‍👧", count: 6))
    }
}
