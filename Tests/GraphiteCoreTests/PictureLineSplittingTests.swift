/**
 * File: PictureLineSplittingTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Making room to write between the pictures of a line, above it and below it: the note's text and where the
 *              cursor is in it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

import XCTest
@testable import GraphiteCore

final class PictureLineSplittingTests: XCTestCase {
    private static let row = "![[1.jpg]] ![[2.jpg]] ![[3.jpg]] ![[4.jpg]] ![[5.jpg]]"

    /// The note after room is made at `¦` in `note`, with `¦` where the cursor is then; nil when none is made.
    private func opened(_ note: String) -> String? {
        let text = note as NSString
        let mark = text.range(of: "¦")
        let source = text.replacingCharacters(in: mark, with: "") as NSString
        guard let edit = PictureLineSplitting.openingLine(at: mark.location, in: source) else { return nil }
        let result = source.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return result.replacingCharacters(in: edit.selectionAfter, with: "¦")
    }

    func testBetweenTwoPhotosTheRowIsSplitWithNoSpaceLeft() {
        let split = "Before.\n\n![[1.jpg]] ![[2.jpg]]\n\n¦\n\n![[3.jpg]] ![[4.jpg]] ![[5.jpg]]\n\nAfter.\n"
        for row in [Self.row.replacingOccurrences(of: "2.jpg]]", with: "2.jpg]]¦"), Self.row.replacingOccurrences(of: " ![[3", with: " ¦![[3")] {
            XCTAssertEqual(opened("Before.\n\n\(row)\n\nAfter.\n"), split)
        }
        XCTAssertEqual(opened("![[1.jpg]]¦   ![[2.jpg]]"), "![[1.jpg]]\n\n¦\n\n![[2.jpg]]")
        XCTAssertEqual(opened("![[1.jpg]]¦![[2.jpg]]"), "![[1.jpg]]\n\n¦\n\n![[2.jpg]]")
        XCTAssertEqual(opened("![[1.jpg|200]]¦ ![2|300x200](2.jpg)"), "![[1.jpg|200]]\n\n¦\n\n![2|300x200](2.jpg)")
    }

    func testBothRowsAreGridsAfterwards() throws {
        let result = try XCTUnwrap(opened(Self.row.replacingOccurrences(of: "2.jpg]]", with: "2.jpg]]¦")))
        let lines = result.components(separatedBy: "\n")
        XCTAssertEqual(PictureRows.pictures(onLine: lines[0])?.map(\.target), ["1.jpg", "2.jpg"])
        XCTAssertEqual(PictureRows.pictures(onLine: lines[4])?.map(\.target), ["3.jpg", "4.jpg", "5.jpg"])
    }

    func testAfterTheLastPhotoALineIsAddedBelow() {
        XCTAssertEqual(opened("\(Self.row)¦\n\nAfter."), "\(Self.row)\n\n¦\n\nAfter.")
        XCTAssertEqual(opened("\(Self.row)¦\nAfter."), "\(Self.row)\n\n¦\n\nAfter.")
        XCTAssertEqual(opened("\(Self.row)¦ \nAfter."), "\(Self.row) \n\n¦\n\nAfter.")
        XCTAssertEqual(opened("\(Self.row)¦"), "\(Self.row)\n\n¦", "The note's last line, without a line break.")
        XCTAssertEqual(opened("\(Self.row)¦\n"), "\(Self.row)\n\n¦")
    }

    func testBeforeTheFirstPhotoALineIsAddedAbove() {
        XCTAssertEqual(opened("Before.\n\n¦\(Self.row)"), "Before.\n\n¦\n\n\(Self.row)")
        XCTAssertEqual(opened("Before.\n¦\(Self.row)"), "Before.\n\n¦\n\n\(Self.row)")
        XCTAssertEqual(opened("¦\(Self.row)"), "¦\n\n\(Self.row)")
        XCTAssertEqual(opened("\n¦\(Self.row)"), "¦\n\n\(Self.row)")
        XCTAssertEqual(opened("---\ntags: a\n---\n¦\(Self.row)"), "---\ntags: a\n---\n\n¦\n\n\(Self.row)")
    }

    /// Room that is there is used, and the note is not changed.
    func testEmptyLinesThatAreThereAreUsed() {
        for (note, expected) in [("\(Self.row)¦\n\n\n\nAfter.", "\(Self.row)\n\n¦\n\nAfter."), ("\(Self.row)¦\n\n", "\(Self.row)\n\n¦"),
                                 ("Before.\n\n\n\n¦\(Self.row)", "Before.\n\n¦\n\n\(Self.row)"), ("\n\n¦\(Self.row)", "¦\n\n\(Self.row)")] {
            XCTAssertEqual(opened(note), expected)
            let source = note.replacingOccurrences(of: "¦", with: "") as NSString
            let edit = PictureLineSplitting.openingLine(at: (note as NSString).range(of: "¦").location, in: source)
            XCTAssertEqual(edit?.changesText(source), false)
        }
        XCTAssertEqual(opened("\(Self.row)¦\n\n\nAfter."), "\(Self.row)\n\n¦\n\nAfter.")
    }

    func testANoteWithWindowsLineBreaksKeepsThem() {
        XCTAssertEqual(opened("Before.\r\n\r\n![[1.jpg]]¦ ![[2.jpg]]\r\n\r\nAfter."),
                       "Before.\r\n\r\n![[1.jpg]]\r\n\r\n¦\r\n\r\n![[2.jpg]]\r\n\r\nAfter.")
        XCTAssertEqual(opened("![[1.jpg]] ![[2.jpg]]¦\r\nAfter."), "![[1.jpg]] ![[2.jpg]]\r\n\r\n¦\r\n\r\nAfter.")
        XCTAssertEqual(opened("Before.\r\n¦![[1.jpg]] ![[2.jpg]]"), "Before.\r\n\r\n¦\r\n\r\n![[1.jpg]] ![[2.jpg]]")
    }

    func testAPhotoAloneOnItsLineHasALineAboveAndBelow() {
        XCTAssertEqual(opened("![[1.jpg]]¦\n![[2.jpg]]"), "![[1.jpg]]\n\n¦\n\n![[2.jpg]]")
        XCTAssertEqual(opened("![[1.jpg]]\n¦![[2.jpg]]"), "![[1.jpg]]\n\n¦\n\n![[2.jpg]]")
    }

    func testTextOnThePhotosLineStaysOnItsSide() {
        XCTAssertEqual(opened("See ![[1.jpg]]¦ and ![[2.jpg]]"), "See ![[1.jpg]]\n\n¦\n\nand ![[2.jpg]]")
        XCTAssertEqual(opened("See ¦![[1.jpg]] here"), "See\n\n¦\n\n![[1.jpg]] here")
    }

    func testTheNameOfALineStaysWithIt() {
        XCTAssertEqual(opened("![[1.jpg]] ![[2.jpg]]¦ ^photos\n\nAfter."), "![[1.jpg]] ![[2.jpg]] ^photos\n\n¦\n\nAfter.")
        XCTAssertEqual(opened("![[1.jpg]]¦\n^photo\n\nAfter."), "![[1.jpg]]\n^photo\n\n¦\n\nAfter.")
    }

    /// Photos indented under a list item stay the item's, and what is written between them too.
    func testAnIndentedLineKeepsItsIndentation() {
        XCTAssertEqual(opened("- Item\n\n  ![[1.jpg]]¦ ![[2.jpg]]\n"), "- Item\n\n  ![[1.jpg]]\n\n  ¦\n\n  ![[2.jpg]]\n")
        XCTAssertEqual(opened("- Item\n\n  ![[1.jpg]] ![[2.jpg]]¦\n\nAfter."), "- Item\n\n  ![[1.jpg]] ![[2.jpg]]\n\n  ¦\n\nAfter.")
    }

    func testNoRoomIsMadeAwayFromAPictureOrWhereAMarkerHoldsTheLine() {
        for note in ["![[1.j¦pg]] ![[2.jpg]]", "Some ¦text", "- ![[1.jpg]]¦ ![[2.jpg]]", "> ![[1.jpg]]¦ ![[2.jpg]]", "| ![[1.jpg]]¦ | b |",
                     "# ![[1.jpg]]¦ ![[2.jpg]]", "![[Other note]]¦"] {
            XCTAssertNil(opened(note), note)
        }
    }

    /// On the iPad and the Mac the row's Markdown shows once the cursor is in it, and Return makes the same room.
    func testReturnBetweenTwoPicturesSplitsTheirLine() throws {
        func typing(_ typed: String, in note: String) -> String? {
            let mark = (note as NSString).range(of: "¦")
            let text = (note as NSString).replacingCharacters(in: mark, with: "") as NSString
            return PictureLineSplitting.returnBetweenPictures(typed: typed, replacing: NSRange(location: mark.location, length: 0), in: text).map { edit in
                (text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString).replacingCharacters(in: edit.selectionAfter, with: "¦")
            }
        }
        for row in ["![[1.jpg|200]]¦  ![[2.jpg|200]]", "![[1.jpg|200]] ¦ ![[2.jpg|200]]", "![[1.jpg|200]]  ¦![[2.jpg|200]]"] {
            XCTAssertEqual(typing("\n", in: row), "![[1.jpg|200]]\n\n¦\n\n![[2.jpg|200]]")
        }
        XCTAssertNil(typing("a", in: "![[1.jpg]]¦ ![[2.jpg]]"))
        for note in ["![[1.jpg]] ![[2.jpg]]¦", "¦![[1.jpg]] ![[2.jpg]]", "![[1.j¦pg]] ![[2.jpg]]", "![[1.jpg]]¦ and ![[2.jpg]]", "- ![[1.jpg]]¦ ![[2.jpg]]"] {
            XCTAssertNil(typing("\n", in: note), note)
        }
    }

    // MARK: Gaps of a row

    func testARowHasAGapOnEachSideOfEveryPhoto() {
        let row = PictureGap.locations(onLineAt: 0, in: "![[1.jpg]] ![[2.jpg]]\n" as NSString)
        XCTAssertEqual(row, [0, 10, 21])
        XCTAssertEqual(PictureGap.locations(onLineAt: 0, in: "![[1.jpg]]" as NSString), [0, 10], "A photo alone on its line")
        XCTAssertEqual(PictureGap.locations(onLineAt: 0, in: "![[1.jpg|200]] ![[2.jpg|200]]" as NSString), [0, 14, 29], "Photos with a size")
        for line in ["![[1.jpg]] text ![[2.jpg]]", "- ![[1.jpg]]", "> ![[1.jpg]]", "![[Note]]", "![[Paper.pdf]]", "Text", ""] {
            XCTAssertNil(PictureGap.locations(onLineAt: 0, in: line as NSString), line)
        }
    }

    func testATapNamesItsGap() {
        XCTAssertEqual(PictureGap(at: PictureCaretPlace(pictureIndex: 1, side: .after), pictureCount: 5), PictureGap(index: 2, cursorPlace: .afterPicture))
        XCTAssertEqual(PictureGap(at: PictureCaretPlace(pictureIndex: 3, side: .before), pictureCount: 5), PictureGap(index: 3, cursorPlace: .beforePicture))
        XCTAssertEqual(PictureGap(at: PictureCaretPlace(pictureIndex: 1, side: .above), pictureCount: 5), PictureGap(index: 0, cursorPlace: .above))
        XCTAssertEqual(PictureGap(at: PictureCaretPlace(pictureIndex: 3, side: .below), pictureCount: 5), PictureGap(index: 5, cursorPlace: .below))
        XCTAssertEqual(PictureGap(at: .endOfLine, pictureCount: 5), PictureGap(index: 5, cursorPlace: .afterPicture))
    }

    /// A photo alone on its line is as wide as the column, and what is written beside it goes above or below it.
    func testBesideAPhotoAloneOnItsLineIsAboveOrBelowIt() {
        XCTAssertEqual(PictureGap(at: PictureCaretPlace(pictureIndex: 0, side: .before), pictureCount: 1), PictureGap(index: 0, cursorPlace: .above))
        XCTAssertEqual(PictureGap(at: PictureCaretPlace(pictureIndex: 0, side: .after), pictureCount: 1), PictureGap(index: 1, cursorPlace: .below))
        XCTAssertEqual(PictureGap(at: .endOfLine, pictureCount: 1), PictureGap(index: 1, cursorPlace: .below))
    }

    func testACursorNoTapPutThereStandsInTheNearestGap() {
        XCTAssertEqual(PictureGap(nearest: 2, among: [0, 10, 21]), PictureGap(index: 0, cursorPlace: .beforePicture))
        XCTAssertEqual(PictureGap(nearest: 11, among: [0, 10, 21]), PictureGap(index: 1, cursorPlace: .afterPicture))
        XCTAssertEqual(PictureGap(nearest: 22, among: [0, 10, 21]), PictureGap(index: 2, cursorPlace: .afterPicture))
        XCTAssertEqual(PictureGap(nearest: 9, among: [0, 10]), PictureGap(index: 1, cursorPlace: .below))
    }

    func testTheEmptyLineBesideThePhotosIsOnlyAboveOrBelowThem() {
        let text = "Text\n\n![[1.jpg]] ![[2.jpg]]\n\nText" as NSString
        func emptyLine(_ cursorPlace: PictureGap.CursorPlace) -> Int? { PictureGap(index: 0, cursorPlace: cursorPlace).emptyLineLocation(besideLineAt: 6, in: text) }
        XCTAssertEqual(emptyLine(.above), 5)
        XCTAssertEqual(emptyLine(.below), 28)
        XCTAssertNil(emptyLine(.beforePicture))
        XCTAssertNil(emptyLine(.afterPicture))
    }

    func testTakingThePhotoBeforeAGapOutLeavesTheCursorWhereItWas() throws {
        let text = "Before.\n![[1.jpg]] ![[2.jpg]] ![[3.jpg]]\nAfter." as NSString
        func removed(beforeGap index: Int) -> String? {
            PictureGap.removingPicture(beforeGap: index, onLineAt: 8, in: text).map { edit in
                (text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString).replacingCharacters(in: edit.selectionAfter, with: "¦")
            }
        }
        XCTAssertEqual(removed(beforeGap: 1), "Before.\n¦![[2.jpg]] ![[3.jpg]]\nAfter.")
        XCTAssertEqual(removed(beforeGap: 2), "Before.\n![[1.jpg]]¦ ![[3.jpg]]\nAfter.")
        XCTAssertEqual(removed(beforeGap: 3), "Before.\n![[1.jpg]] ![[2.jpg]]¦\nAfter.")
        XCTAssertNil(removed(beforeGap: 0))
        XCTAssertNil(removed(beforeGap: 4))
    }

    func testTheCursorStandsInTheMiddleOfTheGap() {
        let frames = [CGRect(x: 0, y: 10, width: 100, height: 100), CGRect(x: 104, y: 10, width: 100, height: 100), CGRect(x: 0, y: 114, width: 100, height: 100)]
        func cursor(_ index: Int, after: Bool, fromTheRight: Bool = false) -> CGRect? {
            PictureGap(index: index, cursorPlace: after ? .afterPicture : .beforePicture).cursorFrame(among: frames, width: 2, spacing: 4, runsFromRightToLeft: fromTheRight)
        }
        XCTAssertEqual(cursor(1, after: true), CGRect(x: 101, y: 10, width: 2, height: 100))
        XCTAssertEqual(cursor(1, after: false), CGRect(x: 101, y: 10, width: 2, height: 100))
        XCTAssertEqual(cursor(2, after: false), CGRect(x: -3, y: 114, width: 2, height: 100), "Before the first photo of the second row.")
        XCTAssertEqual(cursor(2, after: true), CGRect(x: 205, y: 10, width: 2, height: 100), "After the last photo of the first row.")
        XCTAssertEqual(cursor(1, after: true, fromTheRight: true), CGRect(x: -3, y: 10, width: 2, height: 100))
        XCTAssertNil(cursor(4, after: true))
    }

    /// Between two lines there is no line yet for the cursor to stand on, and below a note's last line there is room for one.
    func testAboveAndBelowThePhotosTheCursorLiesFlatAndStandsWhereTheNoteEnds() {
        let frames = [CGRect(x: 10, y: 20, width: 100, height: 100), CGRect(x: 114, y: 20, width: 100, height: 100), CGRect(x: 10, y: 124, width: 100, height: 100)]
        func cursor(_ cursorPlace: PictureGap.CursorPlace, fromTheRight: Bool = false, line: PictureGap.LineAfterNote? = nil) -> CGRect? {
            PictureGap(index: 0, cursorPlace: cursorPlace).cursorFrame(among: frames, width: 2, spacing: 4, runsFromRightToLeft: fromTheRight, lineAfterNote: line)
        }
        XCTAssertEqual(cursor(.above), CGRect(x: 10, y: 13, width: 44, height: 2))
        XCTAssertEqual(cursor(.below), CGRect(x: 10, y: 229, width: 44, height: 2))
        XCTAssertEqual(cursor(.below, fromTheRight: true), CGRect(x: 170, y: 229, width: 44, height: 2))
        let line = PictureGap.LineAfterNote(distance: 30, height: 20)
        XCTAssertEqual(cursor(.below, line: line), CGRect(x: 10, y: 254, width: 2, height: 20))
        XCTAssertNil(PictureGap(index: 0, cursorPlace: .above).cursorFrame(among: [], width: 2, spacing: 4, runsFromRightToLeft: false))
    }

    /// Text put at a gap by a way of typing the editor is not asked about moves to a line of its own.
    func testTextThatArrivedInAGapMovesToItsOwnLine() throws {
        let text = "![[1.jpg]]hello ![[2.jpg]]\n" as NSString
        let edit = try XCTUnwrap(PictureLineSplitting.movingToItsLine(NSRange(location: 10, length: 5), in: text))
        XCTAssertEqual(text.replacingCharacters(in: edit.range, with: edit.replacement), "![[1.jpg]]\n\nhello\n\n![[2.jpg]]\n")
        XCTAssertEqual(edit.selectionAfter, NSRange(location: 17, length: 0))
        XCTAssertNil(PictureLineSplitting.movingToItsLine(NSRange(location: 2, length: 1), in: text))
    }
}
