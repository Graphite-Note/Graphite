/**
 * File: PhoneWritingTests.swift
 * -----------------------------
 * Layer: Tests
 * Description: Writing a note on the phone: the picture grid's columns and squares, a document's card, the tap areas
 *              larger than what is drawn, a `/` listing the Add menu's entries first, and Add from the reading view.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PhoneWritingTests: XCTestCase {
    // MARK: Picture grid

    func testTwoOrFourPicturesTakeTwoColumnsAndOtherCountsThree() {
        XCTAssertEqual([2, 3, 4, 5, 6, 9].map(PictureGridLayout.columnCount(forPictureCount:)), [2, 3, 2, 3, 3, 3])
    }

    func testTilesAreSquaresFillingTheColumnWidthInRows() {
        let frames = PictureGridLayout.frames(count: 3, width: 358)
        XCTAssertEqual(frames.map(\.width), [116, 116, 116])
        XCTAssertEqual(frames.map(\.height), [116, 116, 116])
        XCTAssertEqual(frames.map(\.minX), [0, 120, 240])
        let fourFrames = PictureGridLayout.frames(count: 4, width: 358)
        XCTAssertEqual(fourFrames[2].minY, fourFrames[0].maxY + PictureGridLayout.spacing, "Two by two.")
        XCTAssertEqual(PictureGridLayout.height(count: 4, width: 358), 2 * 177 + 4)
    }

    // MARK: Document card

    func testADocumentCardNamesTheKindAndTheSize() {
        XCTAssertEqual(DocumentCard.details(forExtension: "docx", byteCount: nil), "Document")
        XCTAssertTrue(DocumentCard.details(forExtension: "xlsx", byteCount: 48_000).hasPrefix("Spreadsheet · "))
        XCTAssertEqual(DocumentCard.kindName(forExtension: "zip"), "Archive")
        XCTAssertEqual(DocumentCard.kindName(forExtension: "dwg"), "DWG file")
        XCTAssertEqual(DocumentCard.systemImage(forExtension: "pages"), "doc.richtext")
    }

    // MARK: Tap areas

    func testACheckboxTakesATapInTheMarginBeforeItAndBarelyTowardsItsText() {
        let drawn = CGRect(x: 30, y: 100, width: 16, height: 18)
        let area = PhoneTapTargets.checkboxArea(around: drawn)
        XCTAssertGreaterThanOrEqual(area.height, 44)
        XCTAssertEqual(area.midY, drawn.midY)
        XCTAssertTrue(area.contains(CGPoint(x: 14, y: 109)), "In the margin before the box.")
        XCTAssertTrue(area.contains(CGPoint(x: 38, y: 88)), "Above the box, inside the larger area.")
        XCTAssertFalse(area.contains(CGPoint(x: 52, y: 109)), "The task's text keeps its taps.")
    }

    /// Found in the review of the combined round: a tap anywhere in a nested task's indentation, or at the start of the
    /// line below, ticked it. Only the area around the drawn box does, its hidden list mark included.
    func testANestedTasksIndentationOutsideTheAreaDoesNotTickItAndInsideDoes() {
        // A task nested two levels deep: its box drawn 64 points in, 16 wide, on a line 20 tall.
        let drawnBox = CGRect(x: 64, y: 200, width: 16, height: 20)
        XCTAssertFalse(PhoneTapTargets.isOnCheckbox(CGPoint(x: 20, y: 210), drawnInMarkup: drawnBox), "In the indentation, far from the box.")
        XCTAssertFalse(PhoneTapTargets.isOnCheckbox(CGPoint(x: 70, y: 240), drawnInMarkup: drawnBox), "The start of the line below.")
        XCTAssertTrue(PhoneTapTargets.isOnCheckbox(CGPoint(x: 54, y: 210), drawnInMarkup: drawnBox), "The hidden list mark before the box.")
        XCTAssertTrue(PhoneTapTargets.isOnCheckbox(CGPoint(x: 72, y: 225), drawnInMarkup: drawnBox), "Just below the box, inside 44 points.")
        XCTAssertTrue(PhoneTapTargets.isOnCheckbox(CGPoint(x: 64, y: 210), drawnInMarkup: CGRect(x: 64, y: 200, width: 0, height: 20)),
                      "A box whose characters take no width is a square of the line's height.")
    }

    /// Found in the accessibility review of 2026-12-03: the chevron's button is 28 points square, and its area, with the
    /// reach the phone gives it, was 42 points wide.
    func testAFoldChevronsAreaIsAtLeast44PointsEachWay() {
        XCTAssertGreaterThanOrEqual(PhoneTapTargets.chevronAreaSize.width, PhoneTapTargets.minimumSide)
        XCTAssertGreaterThanOrEqual(PhoneTapTargets.chevronAreaSize.height, PhoneTapTargets.minimumSide)
        XCTAssertLessThanOrEqual(PhoneTapTargets.chevronTrailingReach, 2, "Towards the heading's text only a little, as a tap there is the text's.")
    }

    #if canImport(UIKit)
    func testAFoldChevronTakesTapsOutsideItsFrame() {
        let button = OutsetHitButton(frame: CGRect(x: 0, y: 0, width: 28, height: 28))
        button.hitOutset = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 2)
        XCTAssertTrue(button.point(inside: CGPoint(x: -10, y: -6), with: nil))
        XCTAssertFalse(button.point(inside: CGPoint(x: 31, y: 14), with: nil))
    }
    #endif

    // MARK: Slash commands

    func testOnThePhoneASlashListsTheAddMenusEntriesFirstAndNotTwice() {
        var actions = EditorActions()
        actions.choosePhoto = {}
        actions.attach = {}
        actions.draw = {}
        let menuActions = EditorContextMenuActions(run: { _ in }, noteState: { ("" as NSString, NSRange(location: 0, length: 0)) }, apply: { _ in },
                                                   insertBlock: { _ in }, colors: nil, insertColor: { _, _ in }, linkToNote: {}, template: nil)
        var chosen: [NoteAddMenuEntry] = []
        let entries = SlashCommandList.entries(menuEntries: EditorContextMenuContent.slashMenuEntries(actions: menuActions, editorActions: actions),
                                               paletteCommands: [],
                                               leadingEntries: NoteAddMenuEntry.slashEntries(for: actions) { entry in chosen.append(entry) },
                                               leavingOutMenuTitles: NoteAddMenuEntry.insertMenuTitlesReplacedOnThePhone)
        let titles = entries.map(\.title)
        XCTAssertEqual(Array(titles.prefix(5)), ["Photos", "Files", "Link to Note", "Table", "Drawing"])
        for replaced in NoteAddMenuEntry.insertMenuTitlesReplacedOnThePhone {
            let ownTitleOfAnAddEntry = NoteAddMenuEntry.allCases.contains { entry in entry.title == replaced }
            XCTAssertLessThanOrEqual(titles.filter { title in title == replaced }.count, ownTitleOfAnAddEntry ? 1 : 0,
                                     "\(replaced) is listed once, as its Add entry.")
        }
        XCTAssertTrue(titles.contains("Callout"), "The rest of the Insert menu stays.")
        if case .command(let run) = entries[3].action { run() }
        XCTAssertEqual(chosen, [.table])
    }

    // MARK: Add from the reading view

    /// Found in the review of the combined round: Link to Note from the reading view wrote `[[]]` before the editor showed,
    /// and closing the suggestions left it saved. It is taken off the end while the note still ends with it as written.
    func testAnEmptyLinkLeftByTheReadingViewIsTakenBackOnlyWhileUntouched() {
        let removal = EmptyLinkCleanup.removalEdit(of: "\n[[]]", in: "Shopping\n[[]]")
        XCTAssertEqual(removal?.range, NSRange(location: 8, length: 5))
        XCTAssertEqual(removal?.replacement, "")
        XCTAssertNil(EmptyLinkCleanup.removalEdit(of: "\n[[]]", in: "Shopping\n[[Ideas]]"), "A note was chosen.")
        XCTAssertNil(EmptyLinkCleanup.removalEdit(of: "[[]]", in: "[[]] and more"), "Typed after it.")
    }

    func testALinkAddedFromTheReadingViewStartsOnALineOfItsOwnAtTheEnd() {
        let edit = NoteAddEntryRunner.linkAtTheEndEdit(in: "Shopping")
        XCTAssertEqual(edit.replacement, "\n[[]]")
        XCTAssertEqual(edit.range, NSRange(location: 8, length: 0))
        XCTAssertEqual(edit.selectionAfter, NSRange(location: 11, length: 0), "Between the brackets.")
        XCTAssertEqual(NoteAddEntryRunner.linkAtTheEndEdit(in: "Shopping\n").replacement, "[[]]")
        XCTAssertEqual(NoteAddEntryRunner.linkAtTheEndEdit(in: "").replacement, "[[]]")
        XCTAssertEqual(NoteAddEntryRunner.linkAtTheEndEdit(in: "a\r\nb\r\n").replacement, "[[]]", "A Windows note's last line has ended too.")
        let windowsEdit = NoteAddEntryRunner.linkAtTheEndEdit(in: "a\r\nb")
        XCTAssertEqual(windowsEdit.replacement, "\r\n[[]]")
        XCTAssertEqual(windowsEdit.selectionAfter, NSRange(location: 8, length: 0))
    }

    func testATemplateWithPropertiesAddedFromTheReadingViewStartsOnALineOfItsOwn() {
        let edit = TemplateInsertion.endOfNoteEdit(inserting: "---\ntags: [x]\n---\n## Notes", into: "Last sentence", declaredTypes: [:])
        let result = ("Last sentence" as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertTrue(result.hasSuffix("---\nLast sentence\n## Notes"), result)
        XCTAssertEqual(edit.selectionAfter.location, (result as NSString).length)
        XCTAssertEqual(TemplateInsertion.endOfNoteEdit(inserting: "## Notes", into: "a\r\n", declaredTypes: [:]).replacement, "## Notes")
        XCTAssertEqual(TemplateInsertion.endOfNoteEdit(inserting: "a\r\nb", into: "One line", declaredTypes: [:]).replacement, "\r\na\r\nb",
                       "A note of one line gets one kind of line break, the template's.")
    }
}
