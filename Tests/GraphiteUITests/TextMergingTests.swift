/**
 * File: TextMergingTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: What was typed and what a plugin or a rename wrote meanwhile become one text, place by place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteUI

final class TextMergingTests: XCTestCase {
    /// A note that links to the renamed one twice: typing between the links asked which version to keep.
    func testTypingBetweenTwoUpdatedLinksStays() {
        XCTAssertEqual(TextDifference.merging(edit: "[[Old]]\nfirst typed\n[[Old]]\n", with: "[[New]]\nfirst\n[[New]]\n", bothMadeFrom: "[[Old]]\nfirst\n[[Old]]\n"),
                       "[[New]]\nfirst typed\n[[New]]\n")
        XCTAssertEqual(TextDifference.merging(edit: "- [[Old#A]]\n- [[Old#B]] typed\n- [[Old#C]]", with: "- [[New#A]]\n- [[New#B]]\n- [[New#C]]",
                                              bothMadeFrom: "- [[Old#A]]\n- [[Old#B]]\n- [[Old#C]]"),
                       "- [[New#A]]\n- [[New#B]] typed\n- [[New#C]]")
    }

    /// A plugin that dates a note and ends it with a new line, while its last sentence gets its full stop.
    func testTypingAtTheEndIsNeitherDoubledNorPutOnTheNextLine() {
        let base = "---\ndate: 1\n---\ntext"
        XCTAssertEqual(TextDifference.merging(edit: base + ".", with: "---\ndate: 2\n---\ntext.\n", bothMadeFrom: base), "---\ndate: 2\n---\ntext.\n",
                       "The plugin had the full stop.")
        XCTAssertNil(TextDifference.merging(edit: base + ".", with: "---\ndate: 2\n---\ntext\n", bothMadeFrom: base),
                     "It had not, and wrote in the same place.")
        XCTAssertNil(TextDifference.merging(edit: "hello.", with: "hallo. And", bothMadeFrom: "hello"), "Whether it had cannot be told.")
    }

    func testTypingInSeveralPlacesStays() {
        XCTAssertEqual(TextDifference.merging(edit: "a1\nb\nc3\nd\n", with: "a\nB\nc\nD\ne\n", bothMadeFrom: "a\nb\nc\nd\n"), "a1\nB\nc3\nD\ne\n")
    }

    func testChangedPlacesRebuildTheNewText() {
        let texts = ["", "a", "a\nb\nc", "a\r\nb\r\n", "x\na\nb\nb\nc\n", "é\nb", "e\u{301}\nb", "👩‍👩‍👧\nc", "a\nb\nc\nd\ne", "c\nb\na\n"]
        for oldText in texts {
            for newText in texts {
                let rebuiltText = NSMutableString(string: oldText)
                for place in TextDifference.changedPlaces(from: oldText as NSString, to: newText as NSString).reversed() {
                    rebuiltText.replaceCharacters(in: place.replacedRange, with: (newText as NSString).substring(with: place.replacementRange))
                }
                XCTAssertTrue(rebuiltText.isEqual(to: newText), "\(oldText.debugDescription) to \(newText.debugDescription)")
            }
        }
    }

    /// Too many lines to compare one by one: taken as one place, which never merges typing inside it.
    func testALongRewrittenTextIsOnePlace() {
        let oldText = (0..<1_500).map { number in "old \(number)\n" }.joined(), newText = (0..<1_500).map { number in "new \(number)\n" }.joined()
        XCTAssertEqual(TextDifference.changedPlaces(from: oldText as NSString, to: newText as NSString).count, 1)
        XCTAssertNil(TextDifference.merging(edit: oldText.replacingOccurrences(of: "old 700\n", with: "old 700 typed\n"), with: newText, bothMadeFrom: oldText))
    }
}
