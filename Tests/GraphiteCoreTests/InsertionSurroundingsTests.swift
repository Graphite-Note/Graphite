/**
 * File: InsertionSurroundingsTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Where a drawing recovered after the app ended goes in its note: at its place while the note is the same, and
 *              in a note that changed never inside other text, a table or a code block, and never over anything.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class InsertionSurroundingsTests: XCTestCase {
    /// `currentText` with `![[D]]` put where a drawing begun at `|` in `marked` goes.
    private func text(recoveringADrawingBegunIn marked: String, in currentText: String) -> String {
        let location = (marked as NSString).range(of: "|").location
        let surroundings = InsertionSurroundings(of: location, in: marked.replacingOccurrences(of: "|", with: ""))
        let source = currentText as NSString
        let place = NSRange(location: surroundings.insertionLocation(in: currentText), length: 0)
        return source.replacingCharacters(in: place, with: MarkdownBlockInsertion.text(inserting: "![[D]]", into: source, replacing: place))
    }

    func testInAnUnchangedNoteTheDrawingGoesWhereItWasBegun() {
        XCTAssertEqual(text(recoveringADrawingBegunIn: "One.\n|\nTwo.\n", in: "One.\n\nTwo.\n"), "One.\n![[D]]\n\nTwo.\n")
        XCTAssertEqual(text(recoveringADrawingBegunIn: "One| two", in: "One two"), "One\n![[D]]\n two", "The cursor's own place, as without a crash.")
    }

    func testThePlaceIsFoundAgainWhenOnlyOneSideOfItChanged() {
        XCTAssertEqual(text(recoveringADrawingBegunIn: "One.\n|\nTwo.\n", in: "A new paragraph 🎉.\n\nOne.\n\nTwo.\n"), "A new paragraph 🎉.\n\nOne.\n![[D]]\n\nTwo.\n")
        XCTAssertEqual(text(recoveringADrawingBegunIn: "One.\r\n|\r\nTwo.\r\n", in: "One.\r\n\r\nTwo.\r\nThree.\r\n"), "One.\r\n![[D]]\r\n\r\nTwo.\r\nThree.\r\n")
    }

    func testTextWrittenOnAtThePlaceIsNotSplit() {
        XCTAssertEqual(text(recoveringADrawingBegunIn: "One.\n\nTwo|", in: "One.\n\nTwo and more\n"), "One.\n\nTwo and more\n![[D]]\n")
    }

    func testANoteWhollyRewrittenGetsTheDrawingAtItsEnd() {
        XCTAssertEqual(text(recoveringADrawingBegunIn: "One.\n|\nTwo.\n", in: "Another beginning.\n\nAnother end."), "Another beginning.\n\nAnother end.\n![[D]]\n")
        XCTAssertEqual(text(recoveringADrawingBegunIn: "A long note.\n|", in: "Short."), "Short.\n![[D]]\n")
    }

    func testTheDrawingStaysOutOfCodeFormulasAndTables() {
        XCTAssertEqual(text(recoveringADrawingBegunIn: "One.\n\n```\na\n|```\n", in: "Uno.\n\n```\na\n```\n"), "Uno.\n\n```\na\n```\n![[D]]\n")
        XCTAssertEqual(text(recoveringADrawingBegunIn: "a|b", in: "Text.\n\n```swift\nlet a = 1"), "Text.\n\n![[D]]\n```swift\nlet a = 1", "Before code that is not closed.")
        XCTAssertEqual(text(recoveringADrawingBegunIn: "a|b", in: "- item\n- ```\n  code"), "- item\n![[D]]\n- ```\n  code")
        XCTAssertEqual(text(recoveringADrawingBegunIn: "a|b", in: "Text.\n\n$$\nx^2\n"), "Text.\n\n![[D]]\n$$\nx^2\n")
        let table = "| a | b |\n| - | - |\n| 1 | 2 |"
        let recovered = text(recoveringADrawingBegunIn: "x|y", in: table)
        XCTAssertTrue(recovered.hasPrefix(table + "\n"), recovered)
    }
}
