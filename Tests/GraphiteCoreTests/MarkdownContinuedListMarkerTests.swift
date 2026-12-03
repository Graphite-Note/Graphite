/**
 * File: MarkdownContinuedListMarkerTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: A list marker typed right after the one Return put on a continued item confirms it instead of adding a second.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import XCTest
@testable import GraphiteCore

final class MarkdownContinuedListMarkerTests: XCTestCase {
    private func applying(_ edit: MarkdownTextEdit?, to text: String) -> String? {
        edit.map { edit in (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) }
    }

    /// Return at the end of `item`, then what `continuedListMarkerEnd` reads from the edit.
    private func continuing(_ item: String) throws -> (text: String, markerEnd: Int) {
        let edit = try XCTUnwrap(MarkdownEditing.continuingList(in: item as NSString, selection: NSRange(location: (item as NSString).length, length: 0),
                                                                indentUnit: "\t"))
        let text = try XCTUnwrap(applying(edit, to: item))
        return (text, try XCTUnwrap(MarkdownEditing.continuedListMarkerEnd(of: edit), item))
    }

    /// `typed` and its space typed after the marker Return put on the item after `item`.
    private func confirming(_ typed: String, after item: String) throws -> (text: String, edit: MarkdownTextEdit?) {
        let (continued, markerEnd) = try continuing(item)
        let text = continued + typed
        let edit = MarkdownEditing.confirmingContinuedListMarker(typed: " ", in: text as NSString,
                                                                 selection: NSRange(location: (text as NSString).length, length: 0),
                                                                 continuedMarkerEnd: markerEnd)
        return (applying(edit, to: text) ?? text + " ", edit)
    }

    func testTheContinuedMarkerEndsWhereTheCursorWaitsOnTheNewItem() throws {
        for (item, expectedEnd) in [("- a", 6), ("1. a", 8), ("- [x] a", 14), ("> - a", 10), ("\t- a", 8), ("- a\r\nb", 7)] {
            let itemLine = (item as NSString).components(separatedBy: "\r\n")[0]
            let selection = NSRange(location: (itemLine as NSString).length, length: 0)
            let edit = try XCTUnwrap(MarkdownEditing.continuingList(in: item as NSString, selection: selection, indentUnit: "\t"), item)
            XCTAssertEqual(MarkdownEditing.continuedListMarkerEnd(of: edit), expectedEnd, item)
        }
        let endingTheList = try XCTUnwrap(MarkdownEditing.continuingList(in: "- a\n- " as NSString, selection: NSRange(location: 6, length: 0), indentUnit: "\t"))
        XCTAssertNil(MarkdownEditing.continuedListMarkerEnd(of: endingTheList), "Return on an empty item ends the list and puts no marker.")
        let plainLineBreak = MarkdownTextEdit(range: NSRange(location: 3, length: 0), replacement: "\n", selectionAfter: NSRange(location: 4, length: 0))
        XCTAssertNil(MarkdownEditing.continuedListMarkerEnd(of: plainLineBreak))
    }

    func testATypedBulletNumberOrTaskConfirmsTheContinuedMarker() throws {
        XCTAssertEqual(try confirming("-", after: "- 6 apples").text, "- 6 apples\n- ")
        XCTAssertEqual(try confirming("*", after: "- 6 apples").text, "- 6 apples\n- ", "The list keeps its own bullet.")
        XCTAssertEqual(try confirming("1.", after: "1. one").text, "1. one\n2. ", "The list keeps its next number.")
        XCTAssertEqual(try confirming("2)", after: "1) one").text, "1) one\n2) ")
        XCTAssertEqual(try confirming("-", after: "> - quoted").text, "> - quoted\n> - ")
        XCTAssertEqual(try confirming("-", after: "\t- nested").text, "\t- nested\n\t- ")
        XCTAssertEqual(try confirming("-", after: "- [ ] task").text, "- [ ] task\n- ", "A bullet typed on a continued task takes its checkbox off.")
        XCTAssertEqual(try confirming("-", after: "- [ ] task").edit?.selectionAfter, NSRange(location: 13, length: 0))
    }

    /// `- [ ] ` typed in full after a continued item: the bullet confirms the marker at its
    /// space, and the checkbox typed after it makes the item a task.
    func testATaskTypedInFullAfterAContinuedItemIsATask() throws {
        for item in ["- a", "- [ ] a"] {
            let (continued, markerEnd) = try continuing(item)
            var text = continued + "-"
            let edit = try XCTUnwrap(MarkdownEditing.confirmingContinuedListMarker(typed: " ", in: text as NSString,
                                                                                    selection: NSRange(location: (text as NSString).length, length: 0),
                                                                                    continuedMarkerEnd: markerEnd))
            text = try XCTUnwrap(applying(edit, to: text)) + "[ ] b"
            XCTAssertEqual(text, item + "\n- [ ] b", item)
        }
    }

    func testTextThatIsNoMarkerIsTypedAsItIs() throws {
        XCTAssertNil(try confirming("6", after: "- a").edit, "A number without its dot is the item's text.")
        XCTAssertNil(try confirming("200", after: "- a").edit)
        XCTAssertNil(try confirming("-x", after: "- a").edit)
        XCTAssertNil(try confirming("- 1.", after: "- a").edit, "Only one marker is confirmed.")
        let (continued, markerEnd) = try continuing("- a")
        let typedText = continued + "-"
        XCTAssertNil(MarkdownEditing.confirmingContinuedListMarker(typed: "x", in: typedText as NSString,
                                                                   selection: NSRange(location: (typedText as NSString).length, length: 0),
                                                                   continuedMarkerEnd: markerEnd), "Only the space completes a marker.")
        XCTAssertNil(MarkdownEditing.confirmingContinuedListMarker(typed: " ", in: continued as NSString,
                                                                   selection: NSRange(location: (continued as NSString).length, length: 0),
                                                                   continuedMarkerEnd: markerEnd), "A space right after the marker is the item's text.")
    }

    /// A marker typed elsewhere, on a line that is no longer the continued item, is text.
    func testAMarkerWhereTheContinuedItemNoLongerIsIsTypedAsItIs() {
        let text = "plain line\n-" as NSString
        XCTAssertNil(MarkdownEditing.confirmingContinuedListMarker(typed: " ", in: text, selection: NSRange(location: text.length, length: 0),
                                                                   continuedMarkerEnd: 11))
        let otherLine = "- a\n- \nb-" as NSString
        XCTAssertNil(MarkdownEditing.confirmingContinuedListMarker(typed: " ", in: otherLine, selection: NSRange(location: otherLine.length, length: 0),
                                                                   continuedMarkerEnd: 6))
    }
}
