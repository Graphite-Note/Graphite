/**
 * File: TextMergingTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: What was typed and what a plugin or a rename wrote meanwhile become one text, place by place, the
 *              cursor staying in its text.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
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

    /// The same in one paragraph, which is one line. The cursor of another window stays between them too.
    func testTypingBetweenTwoUpdatedLinksOfAParagraphStays() throws {
        let base = "See [[Old]] and [b](Old.md) or [[Old|c]]\n", updated = "See [[Newer]] and [b](Newer.md) or [[Newer|c]]\n"
        XCTAssertEqual(TextDifference.merging(edit: base.replacingOccurrences(of: "and", with: "and typed"), with: updated, bothMadeFrom: base),
                       updated.replacingOccurrences(of: "and", with: "and typed"))
        XCTAssertEqual(TextDifference.merging(edit: base.replacingOccurrences(of: "|c", with: "|cd"), with: updated, bothMadeFrom: base),
                       updated.replacingOccurrences(of: "|c", with: "|cd"), "Typed in a link, beside the name that changed.")
        XCTAssertNil(TextDifference.merging(edit: base.replacingOccurrences(of: "(Old", with: "(Oxld"), with: updated, bothMadeFrom: base),
                     "Typed in the name itself.")
        let cursor = NSRange(location: (base as NSString).range(of: "and").location, length: 3)
        let change = try XCTUnwrap(TextDifference.changedRanges(from: base as NSString, to: updated as NSString))
        let movedCursor = TextDifference.selection(cursor, from: base as NSString, to: updated as NSString, changedAt: change)
        XCTAssertEqual((updated as NSString).substring(with: movedCursor), "and")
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
        let texts = ["", "a", "a\nb\nc", "a\r\nb\r\n", "x\na\nb\nb\nc\n", "é\nb", "e\u{301}\nb", "👩‍👩‍👧\nc", "a\nb\nc\nd\ne", "c\nb\na\n", "[[a]] b [c](d) [[", "[[ab]] b [c](e) [["]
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

    /// Another device dated the note and added a line at its end: the cursor between the two went to the end of the note.
    func testTheCursorStaysInItsTextBetweenTwoChangesMadeElsewhere() throws {
        func selection(_ marked: String, to newText: String) throws -> String {
            let start = (marked as NSString).range(of: "‹").location, end = (marked as NSString).range(of: "›").location - 1
            let oldText = marked.replacingOccurrences(of: "‹", with: "").replacingOccurrences(of: "›", with: "") as NSString
            let change = try XCTUnwrap(TextDifference.changedRanges(from: oldText, to: newText as NSString))
            let moved = TextDifference.selection(NSRange(location: start, length: end - start), from: oldText, to: newText as NSString, changedAt: change)
            let markedText = NSMutableString(string: newText)
            markedText.insert("›", at: NSMaxRange(moved))
            markedText.insert("‹", at: moved.location)
            return markedText as String
        }
        for newline in ["\n", "\r\n"] {
            func note(_ lines: String...) -> String { lines.joined(separator: newline) }
            // The line itself was changed at one end, and another line came right beside it.
            XCTAssertEqual(try selection(note("Before af‹›ter.", ""), to: note("Dated. Before after.", "Added", "")),
                           note("Dated. Before af‹›ter.", "Added", ""))
            XCTAssertEqual(try selection(note("a", "Before ‹after›."), to: note("a", "Added", "Before after. More")),
                           note("a", "Added", "Before ‹after›. More"))
            XCTAssertEqual(try selection(note("---", "date: 1", "---", "One tw‹›o", "", "three", ""), to: note("---", "date: 12", "---", "One two", "", "three", "four", "")),
                           note("---", "date: 12", "---", "One tw‹›o", "", "three", "four", ""))
            XCTAssertEqual(try selection(note("a", "b", "", "‹›", "c", "d"), to: note("A", "x", "b", "", "", "c", "D")), note("A", "x", "b", "", "‹›", "c", "D"))
            XCTAssertEqual(try selection(note("a", "👩‍👩‍👧 ‹two› é", "c"), to: note("", "a", "👩‍👩‍👧 two é", "C")), note("", "a", "👩‍👩‍👧 ‹two› é", "C"))
        }
        for newline in ["\n", "\r\n"] {
            XCTAssertEqual(try selection(["title  ", "la‹›st"].joined(separator: newline), to: ["title", "last", ""].joined(separator: newline)),
                           ["title", "la‹›st", ""].joined(separator: newline), "The note's last line had no line break, and got one.")
            XCTAssertEqual(try selection(["a", "sta‹ys›", "gone"].joined(separator: newline), to: ["A", "stays"].joined(separator: newline)),
                           ["A", "sta‹ys›"].joined(separator: newline))
        }
        XCTAssertEqual(try selection("a\nold ‹wo›rds\nc\n", to: "A\nnew\nC\n"), "A\nnew‹›\nC\n", "Its own text was written anew: right after it.")
        XCTAssertEqual(try selection("one ‹›two", to: "zero one two"), "zero one ‹›two")
    }
}
