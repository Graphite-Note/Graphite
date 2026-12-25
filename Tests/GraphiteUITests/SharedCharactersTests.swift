/**
 * File: SharedCharactersTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: What two texts share at their ends, read in blocks: the same answer as character by character, sooner.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class SharedCharactersTests: XCTestCase {
    /// The first and the last difference beside the ends of the blocks, where one is easily missed or counted twice.
    func testDifferencesBesideTheEndsOfBlocksAreFound() {
        let block = SharedCharacters.blockLength
        for length in [0, 1, 2, block - 1, block, block + 1, 2 * block, 2 * block + 3] {
            let text = String(repeating: "a", count: length) as NSString
            XCTAssertEqual(SharedCharacters.prefixLength(of: text, and: text, limit: length), length)
            XCTAssertEqual(SharedCharacters.suffixLength(of: text, and: text, limit: length), length)
            for place in Set([0, 1, block - 1, block, block + 1, 2 * block - 1, length - 1]).filter({ place in (0..<length).contains(place) }) {
                let other = text.replacingCharacters(in: NSRange(location: place, length: 1), with: "b") as NSString
                XCTAssertEqual(SharedCharacters.prefixLength(of: text, and: other, limit: length), place, "\(place) of \(length)")
                XCTAssertEqual(SharedCharacters.suffixLength(of: text, and: other, limit: length), length - place - 1, "\(place) of \(length)")
            }
        }
    }

    func testTextsOfOtherLengthsAreComparedFromTheirOwnEnds() {
        let text = "one two three" as NSString, other = "one more two three" as NSString
        XCTAssertEqual(SharedCharacters.prefixLength(of: text, and: other, limit: 13), 4)
        XCTAssertEqual(SharedCharacters.suffixLength(of: text, and: other, limit: 13), 11, "Up to the \"e\" both words end with.")
        XCTAssertEqual(SharedCharacters.suffixLength(of: text, and: other, limit: 3), 3, "No more than was asked.")
        XCTAssertEqual(SharedCharacters.prefixLength(of: "" as NSString, and: other, limit: 0), 0)
    }

    /// The other tabs and panes of a note compare its text with every letter typed. It was asked for one character at a time.
    func testALongTextIsComparedFasterThanCharacterByCharacter() throws {
        let text = String(repeating: "The delay grows with the load.\n", count: 6_000)
        let place = NSRange(location: 90_000, length: 0)
        let before = text as NSString, after = before.replacingCharacters(in: place, with: "x") as NSString
        let change = try XCTUnwrap(TextDifference.changedRanges(from: before, to: after))
        XCTAssertEqual(change.replacedRange, place)
        XCTAssertEqual(change.replacementRange, NSRange(location: 90_000, length: 1))
        XCTAssertEqual(TextDifference.selection(NSRange(location: 100_000, length: 5), from: before, to: after, changedAt: change), NSRange(location: 100_001, length: 5))
        let characterByCharacter = processorTime {
            var sharedLength = 0
            while sharedLength < before.length, before.character(at: sharedLength) == before.character(at: sharedLength) { sharedLength += 1 }
        }
        let inBlocks = processorTime { _ = TextDifference.changedRanges(from: before, to: after) }
        XCTAssertLessThan(inBlocks, characterByCharacter / 2)
    }

    /// The processor time `work` takes on this thread, which other work on the Mac hardly changes; the least of three.
    private func processorTime(of work: () -> Void) -> UInt64 {
        (0..<3).map { _ in
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            work()
            return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
        }.min() ?? 0
    }
}
