/**
 * File: ListRenumberingTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Numbered lists counted again after Tab, Shift-Tab, moved lines, deleted items and pasted lines, in the same edit, as Obsidian's smart lists do.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import Foundation
import XCTest
@testable import GraphiteCore

final class ListRenumberingTests: XCTestCase {
    private func applying(_ edit: MarkdownTextEdit?, to text: String) -> String? {
        edit.map { edit in (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) }
    }

    private func location(of fragment: String, in text: String) -> NSRange {
        NSRange(location: (text as NSString).range(of: fragment).location, length: 0)
    }

    func testTabOnAnItemStartsANestedListAtOneAndTheItemsAfterCountOn() {
        let list = "1. a\n2. b\n3. c\n4. d"
        let indented = MarkdownEditing.indenting(in: list as NSString, selection: location(of: "b", in: list), indentUnit: "\t")
        XCTAssertEqual(applying(indented, to: list), "1. a\n\t1. b\n2. c\n3. d")
        XCTAssertEqual(indented.selectionAfter, NSRange(location: 9, length: 0), "The cursor stays before b.")
        let outdented = MarkdownEditing.outdenting(in: "1. a\n\t1. b\n2. c\n3. d" as NSString, selection: NSRange(location: 9, length: 0), indentUnit: "\t")
        XCTAssertEqual(applying(outdented, to: "1. a\n\t1. b\n2. c\n3. d"), list, "Shift-Tab gives the numbers back.")
    }

    func testAnItemJoiningANestedListTakesTheNextNumberThere() {
        let list = "1. a\n\t1. x\n2. b\n3. c"
        XCTAssertEqual(applying(MarkdownEditing.indenting(in: list as NSString, selection: location(of: "b", in: list), indentUnit: "\t"), to: list),
                       "1. a\n\t1. x\n\t2. b\n2. c")
    }

    func testMovedLinesTakeTheirPlacesNumbers() {
        let list = "1. a\n2. b\n3. c"
        XCTAssertEqual(applying(MarkdownEditing.movingLines(up: true, in: list as NSString, selection: location(of: "c", in: list)), to: list),
                       "1. a\n2. c\n3. b")
        XCTAssertEqual(applying(MarkdownEditing.movingLines(up: false, in: list as NSString, selection: location(of: "a", in: list)), to: list),
                       "1. b\n2. a\n3. c")
        let fromFive = "5. a\n6. b"
        XCTAssertEqual(applying(MarkdownEditing.movingLines(up: true, in: fromFive as NSString, selection: location(of: "b", in: fromFive)), to: fromFive),
                       "5. b\n6. a", "A list starting at 5 still starts at 5.")
    }

    func testListsNumberedAlikeOrWithBulletsAreLeftAsWritten() {
        let alike = "1. a\n1. b\n1. c"
        XCTAssertEqual(applying(MarkdownEditing.movingLines(up: true, in: alike as NSString, selection: location(of: "c", in: alike)), to: alike),
                       "1. a\n1. c\n1. b")
        let bullets = "- a\n- b"
        XCTAssertEqual(applying(MarkdownEditing.indenting(in: bullets as NSString, selection: location(of: "b", in: bullets), indentUnit: "\t"), to: bullets),
                       "- a\n\t- b")
        let quoted = "> 1. a\n> 2. b\n> 3. c"
        XCTAssertEqual(applying(MarkdownEditing.indenting(in: quoted as NSString, selection: location(of: "b", in: quoted), indentUnit: "\t"), to: quoted),
                       "> 1. a\n> \t1. b\n> 2. c")
    }

    func testANumberThatGetsLongerMovesTheCursorWithIt() {
        let list = (1...10).map { number in "\(number). item \(number)" }.joined(separator: "\n")
        let edit = MarkdownEditing.movingLines(up: false, in: list as NSString, selection: location(of: "item 9", in: list))
        let moved = try? XCTUnwrap(applying(edit, to: list))
        XCTAssertTrue(moved?.hasSuffix("9. item 10\n10. item 9") == true, moved ?? "")
        let cursor = edit?.selectionAfter.location ?? 0
        XCTAssertEqual(((moved ?? "") as NSString).substring(from: cursor), "item 9", "The cursor stays before the moved line's text.")
    }

    private func renumbered(replacing fragment: String, with replacement: String, in text: String) -> String? {
        let range = (text as NSString).range(of: fragment)
        return applying(MarkdownEditing.renumberingLists(replacing: range, with: replacement, in: text as NSString, tabSize: 4), to: text)
    }

    func testDeletingAnItemMovesTheItemsAfterItUpANumber() {
        XCTAssertEqual(renumbered(replacing: "2. b\n", with: "", in: "1. a\n2. b\n3. c\n4. d"), "1. a\n2. c\n3. d")
        XCTAssertEqual(renumbered(replacing: "\n2. b", with: "", in: "1. a\n2. b\n3. c"), "1. a\n2. c", "Backspace from the end of the line above.")
        XCTAssertEqual(renumbered(replacing: "\n\t1. x", with: "", in: "1. a\n\t1. x\n\t2. y\n2. b"), "1. a\n\t1. y\n2. b",
                       "A nested list counts from 1 again.")
    }

    func testPastedItemsTakeTheNumbersOfTheirPlace() {
        let list = "1. a\n2. b\n3. c"
        let range = NSRange(location: (list as NSString).range(of: "2. b").location, length: 0)
        let edit = MarkdownEditing.renumberingLists(replacing: range, with: "1. x\n2. y\n", in: list as NSString, tabSize: 4)
        XCTAssertEqual(applying(edit, to: list), "1. a\n2. x\n3. y\n4. b\n5. c")
        XCTAssertEqual(edit?.selectionAfter, NSRange(location: 15, length: 0), "The cursor stays after the pasted lines.")
    }

    func testEditsThatLeaveTheNumbersAloneAreLeftToTheTextView() {
        XCTAssertNil(renumbered(replacing: "b", with: "", in: "1. a\n2. b\n3. c"), "No line break added or removed.")
        XCTAssertNil(renumbered(replacing: "3. c\n", with: "", in: "1. a\n2. b\n3. c\n"), "The last item: nothing after it to count.")
        XCTAssertNil(renumbered(replacing: "two\n", with: "", in: "one\ntwo\nthree"), "No list.")
        XCTAssertNil(renumbered(replacing: "1. b\n", with: "", in: "1. a\n1. b\n1. c\n1. d"), "Numbered alike on purpose.")
        XCTAssertNil(renumbered(replacing: "- b\n", with: "", in: "- a\n- b\n- c"))
    }

    func testNumbersThatGetLongerOrShorterAreCountedWithoutAGap() {
        func list(_ names: [String]) -> String { names.enumerated().map { position, name in "\(position + 1). \(name)" }.joined(separator: "\n") }
        let names = (1...12).map { number in "item \(number)" }
        let range = NSRange(location: ("1. item 1\n" as NSString).length, length: 0)
        let edit = MarkdownEditing.renumberingLists(replacing: range, with: "1. new\n", in: list(names) as NSString, tabSize: 4)
        XCTAssertEqual(applying(edit, to: list(names)), list([names[0], "new"] + names[1...]), "9 becomes 10.")
        XCTAssertEqual(renumbered(replacing: "2. item 2\n", with: "", in: list(names)), list([names[0]] + names[2...]), "10 becomes 9.")
    }

    /// The rest of a nested list stood with its old number, `2.`, below the text of the item moved out: read as Markdown,
    /// it was no list any more but part of that text.
    func testShiftTabOnAnItemOfSeveralLinesStartsTheListLeftBelowItAtOne() {
        for quote in ["", "> "] {
            let list = "- s\n\t1. a\n\t\tmore\n\t2. b\n\t3. c".components(separatedBy: "\n").map { line in quote + line }.joined(separator: "\n")
            XCTAssertEqual(applying(MarkdownEditing.outdenting(in: list as NSString, selection: location(of: "a", in: list), indentUnit: "\t"), to: list),
                           ["- s", "1. a", "\tmore", "\t1. b", "\t2. c"].map { line in quote + line }.joined(separator: "\n"))
        }
    }

    /// Homework numbered from 5 on purpose was counted from 1 when the item above it, or its text, was moved.
    func testANestedListKeepsTheNumberItStartsWith() {
        func moved(_ fragment: String, out: Bool, in list: String) -> String? {
            let selection = location(of: fragment, in: list)
            return applying(out ? MarkdownEditing.outdenting(in: list as NSString, selection: selection, indentUnit: "\t")
                : MarkdownEditing.indenting(in: list as NSString, selection: selection, indentUnit: "\t"), to: list)
        }
        XCTAssertEqual(moved("text", out: false, in: "- a\ntext\n\t5. b\n\t6. c"), "- a\n\ttext\n\t5. b\n\t6. c")
        XCTAssertEqual(moved("a", out: false, in: "1. x\n2. a\n\tmore\n\t5. b\n\t6. c\n3. d"), "1. x\n\t1. a\n\t\tmore\n\t\t5. b\n\t\t6. c\n2. d")
        XCTAssertEqual(moved("a", out: false, in: "- x\r\n- a\r\n\t0. b\r\n\t1. c"), "- x\r\n\t- a\r\n\t\t0. b\r\n\t\t1. c")
        XCTAssertEqual(moved("a", out: true, in: "- s\n\t5. a\n\t\tmore\n\t6. b\n\t7. c"), "- s\n5. a\n\tmore\n\t5. b\n\t6. c", "What is left still starts at 5.")
        XCTAssertEqual(moved("a", out: true, in: "- s\n\t1. a\n\t1. b\n\t1. c"), "- s\n1. a\n\t1. b\n\t1. c", "Numbered alike.")
        XCTAssertEqual(moved("b", out: false, in: "5. a\n6. b\n7. c"), "5. a\n\t1. b\n6. c")
    }

    /// "2. b" right under a line of text is part of that text in Markdown, not a list.
    func testAListLeftRightUnderTextStartsAtOne() {
        for quote in ["", "> "] {
            func lines(_ lines: [String]) -> String { lines.map { line in quote + line }.joined(separator: "\n") }
            let list = lines(["Text", "1. a", "2. b", "3. c"])
            XCTAssertEqual(renumbered(replacing: quote + "1. a\n", with: "", in: list), lines(["Text", "1. b", "2. c"]))
        }
        XCTAssertNil(renumbered(replacing: "line\n", with: "", in: "Text\nline\n1984. A year"), "It was text before.")
    }

    /// The list went on from 2 without its first item. Obsidian gives it the number it started with.
    func testAListWithoutItsFirstItemsStartsWithTheNumberItHad() {
        XCTAssertEqual(renumbered(replacing: "1. a\n2. b\n", with: "", in: "1. a\n2. b\n3. c\n4. d"), "1. c\n2. d")
        XCTAssertEqual(renumbered(replacing: "\n1. a", with: "", in: "Text\n\n1. a\n2. b\n3. c"), "Text\n\n1. b\n2. c")
        XCTAssertEqual(renumbered(replacing: "> 5. a\n", with: "", in: "> 5. a\n> 6. b"), "> 5. b")
        XCTAssertEqual(renumbered(replacing: "\t5. a\n", with: "", in: "- s\n\t5. a\n\t6. b\n\t7. c"), "- s\n\t5. b\n\t6. c")
        XCTAssertNil(renumbered(replacing: "1. a\n", with: "", in: "1. a\n1. b\n1. c"), "Numbered alike on purpose.")
        XCTAssertNil(renumbered(replacing: "1. a\n", with: "", in: "1. a\n\n2) b\n3) c"), "The other list.")
        XCTAssertNil(renumbered(replacing: "Text\n", with: "", in: "Text\n\n2. b\n3. c"), "It started at 2.")
        XCTAssertNil(renumbered(replacing: "HERE", with: "One\n\nTwo\n", in: "1. a\n\nHERE\n2. b"), "Text between two items.")
        let list = "1. a\n2. b\n3. c\n\nText\n" as NSString, first = NSRange(location: 0, length: 5)
        XCTAssertEqual(applying(DraggedTextMove.edit(moving: first, to: list.length, in: list, renumberingListsWithTabSize: 4), to: list as String),
                       "1. b\n2. c\n\nText\n1. a\n", "Dragged out of the list.")
        XCTAssertEqual(applying(MarkdownEditing.replacing(pieces: [first, list.range(of: "Text\n")], with: "", in: list, renumberingListsWithTabSize: 4), to: list as String),
                       "1. b\n2. c\n\n", "Deleted with another piece.")
    }

    /// A quote or callout in an item ended the list, so the items below it kept their numbers.
    func testAQuoteInAnItemDoesNotEndItsList() {
        for quote in ["", "> "] {
            func lines(_ lines: [String]) -> String { lines.map { line in quote + line }.joined(separator: "\n") }
            let list = lines(["1. a", "\t> [!note] Title", "\t> text", "2. b", "3. c", "\t> text", "4. d"])
            XCTAssertEqual(renumbered(replacing: quote + "2. b\n", with: "", in: list), lines(["1. a", "\t> [!note] Title", "\t> text", "2. c", "\t> text", "3. d"]))
            let cursor = (list as NSString).range(of: "2. b")
            XCTAssertEqual(applying(MarkdownEditing.continuingList(in: list as NSString, selection: NSRange(location: NSMaxRange(cursor), length: 0), indentUnit: "\t"), to: list),
                           lines(["1. a", "\t> [!note] Title", "\t> text", "2. b", "3. ", "4. c", "\t> text", "5. d"]))
        }
        let nested = "1. a\n\t> text\n2. b\n3. c\n\t1. d\n\t2. e"
        XCTAssertEqual(renumbered(replacing: "2. b\n", with: "", in: nested), "1. a\n\t> text\n2. c\n\t1. d\n\t2. e")
        XCTAssertEqual(renumbered(replacing: "5. a\n", with: "", in: "5. a\n6. b\n\t1. c"), "5. b\n\t1. c", "The nested list keeps its own numbers.")
        XCTAssertEqual(renumbered(replacing: "3. b\n", with: "", in: "1. a\n> text\n3. b\n4. c"), "1. a\n> text\n3. c", "A quote at the margin ends it.")
    }

    func testAnItemsFurtherLinesDoNotEndItsList() {
        let alike = "1. a\n   more\n1. b\n   more\n1. c\n   more\n1. d"
        XCTAssertNil(renumbered(replacing: "1. b\n   more\n", with: "", in: alike), "A list numbered all alike stays as written.")
        XCTAssertEqual(renumbered(replacing: "\n2. b", with: "", in: "1. a\n2. b\n   more\n3. c\n4. d"), "1. a\n   more\n2. c\n3. d")
        XCTAssertNil(renumbered(replacing: "text", with: "te\n    xt", in: "1. a\n\n    text\n    2. b"), "A list written after a paragraph keeps its number.")
    }

    /// A `>` between two items of a callout's list ended the list, so the items below it kept their numbers.
    func testAListInAQuotePartedByBlankLinesIsOneList() {
        for newline in ["\n", "\r\n"] {
            let list = ["> 1. a", ">    more", ">", "> 2. b", "> ", "> 3. c", ">", "> 4. d"].joined(separator: newline)
            XCTAssertEqual(renumbered(replacing: "> 2. b" + newline + "> " + newline, with: "", in: list),
                           ["> 1. a", ">    more", ">", "> 2. c", ">", "> 3. d"].joined(separator: newline))
        }
        XCTAssertNil(renumbered(replacing: "> > 2. b\n", with: "", in: "> > 1. a\n> > 2. b\n>\n> > 3. c"), "The line between ends the inner quote.")
    }

    /// Under `10.` a bullet indented by three spaces is no longer in the item: it was a list of its own in the reading view and in a PDF.
    func testLinesUnderANumberThatGetsLongerStayInItsItem() {
        func list(_ numbers: ClosedRange<Int>, last: String) -> String { numbers.map { number in "\(number). x\n" }.joined() + last }
        func added(last: String) -> String? {
            let text = list(1...8, last: last)
            return applying(MarkdownEditing.renumberingLists(replacing: NSRange(location: 5, length: 0), with: "2. new\n", in: text as NSString, tabSize: 4), to: text)
        }
        func result(_ last: String) -> String { "1. x\n2. new\n" + (3...9).map { number in "\(number). x\n" }.joined() + last }
        XCTAssertEqual(added(last: "9. a\n   - b\n     - c\n\n   text 🙂\n   ```\n   \tcode\n   ```\n10. d\n   - e\n"),
                       result("10. a\n    - b\n      - c\n\n    text 🙂\n    ```\n    \tcode\n    ```\n11. d\n   - e\n"))
        XCTAssertEqual(added(last: "9. a\r\n   - b\r\n\r\nafter\r\n   - c"), result("10. a\r\n    - b\r\n\r\nafter\r\n   - c"))
        XCTAssertEqual(added(last: "9. a\n   - b\n\t- c\n"), result("10. a\n    - b\n\t - c\n"))
        // They still are in the item, or never were.
        for lines in ["\t- b\n   \n", "    - b\n      - c\n", "  - b\n", "- b\n"] {
            XCTAssertEqual(added(last: "9. a\n" + lines), result("10. a\n" + lines))
        }
        XCTAssertEqual(added(last: "9.\ta\n    - b\n"), result("10.\ta\n    - b\n"))
    }

    /// The first space of `>   - b` belongs to its `>`: under `>9. a` such a line is outside the item, and code there took another space.
    func testLinesInAQuoteWithoutASpaceAfterItsMarkerAreMeasuredFromIt() {
        func added(_ below: String) -> String? {
            let text = (1...9).map { number in ">\(number). x\n" }.joined() + below
            return applying(MarkdownEditing.renumberingLists(replacing: NSRange(location: 6, length: 0), with: ">2. new\n", in: text as NSString, tabSize: 4), to: text)
        }
        let result = ">1. x\n>2. new\n" + (3...10).map { number in ">\(number). x\n" }.joined()
        XCTAssertEqual(added(">    - b\n>      - c\n"), result + ">     - b\n>       - c\n")
        for below in [">   - b\n", ">\n>   ```\n>   code\n>   ```\n", ">     - b\n"] { XCTAssertEqual(added(below), result + below, "Outside the item, or still in it.") }
    }

    func testTheSelectionStaysOnLinesIndentedWithTheirItem() throws {
        let text = (1...9).map { number in "\(number). x\n" }.joined() + "   - b\n10. c"
        let start = location(of: "x\n   - b", in: text).location
        let edit = try XCTUnwrap(MarkdownEditing.movingLines(up: false, in: text as NSString, selection: NSRange(location: start, length: 9)))
        let moved = try XCTUnwrap(applying(edit, to: text))
        XCTAssertTrue(moved.hasSuffix("9. c\n10. x\n    - b"), moved)
        XCTAssertEqual((moved as NSString).substring(with: edit.selectionAfter), "x\n    - b")
    }

    func testNumbersInCodeAndPropertiesAreText() {
        let code = "```\n1. a\n2. b\n3. c\n```\n"
        XCTAssertNil(renumbered(replacing: "2. b\n", with: "", in: code), "A line of code deleted.")
        XCTAssertNil(renumbered(replacing: "2. b\n", with: "", in: "---\nsteps: |\n  1. a\n  2. b\n  3. c\n---\n"), "A line of a property deleted.")
        XCTAssertNil(renumbered(replacing: "HERE", with: "```\n3. x\n7. y\n```\n", in: "Text\nHERE"), "Code pasted.")
        XCTAssertEqual(renumbered(replacing: "2. d\n", with: "", in: code + "1. a\n2. d\n3. c"), code + "1. a\n2. c", "A list after the code.")
    }

    /// Each pasted item read the whole list again: 3,000 took most of a minute.
    func testALongPastedListIsCountedInOnePass() {
        let clock = ContinuousClock()
        for number in [7, 1] {
            let pasted = (1...3_000).map { position in "\(number == 1 ? 1 : position + number). item\n" }.joined()
            var edit: MarkdownTextEdit?
            let duration = clock.measure {
                edit = MarkdownEditing.renumberingLists(replacing: NSRange(location: 5, length: 0), with: pasted, in: "1. a\n\(number == 1 ? 1 : 2). b" as NSString, tabSize: 4)
            }
            XCTAssertEqual(edit == nil, number == 1, "A list numbered all alike stays as pasted.")
            XCTAssertLessThan(duration, .seconds(10))
        }
    }
}
