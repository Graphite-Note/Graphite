/**
 * File: KeyboardBarTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The iPhone keyboard bar's logic: its seven fixed buttons, what it and its panels mark as applied at the
 *              selection, the block at the cursor, the line moves that apply, a link or a table cell at the cursor and
 *              their edits, and the panels' height.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class KeyboardBarTests: XCTestCase {
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    // MARK: The bar

    /// Seven buttons in a fixed order, the same in every context: the bar never scrolls and nothing in it moves.
    func testTheBarHasSevenButtonsInTheirFixedOrder() {
        XCTAssertEqual(PhoneKeyboardBarButton.allCases.map(\.title), ["Attach", "Commands", "Link to Note", "Undo", "Redo", "Format", "Blocks"])
        XCTAssertEqual(PhoneKeyboardBarButton.allCases.map(\.systemImage),
                       ["paperclip", "command", "link.badge.plus", "arrow.uturn.backward", "arrow.uturn.forward", "textformat", "paragraphsign"])
        XCTAssertEqual(PhoneKeyboardBarButton.allCases.compactMap(\.panelPage), [.format, .blocks], "Aa and the block button open the panels.")
    }

    /// The block button names the block at the cursor: ¶ for body text, the level on a heading, the list, the quote or table.
    func testTheBlockButtonFollowsTheBlockAtTheCursor() {
        XCTAssertEqual(state("Just text", cursorAfter: "Just").block, .paragraph)
        XCTAssertEqual(state("### Title", cursorAfter: "Ti").block, .heading(level: 3))
        XCTAssertEqual(state("- item", cursorAfter: "it").block, .bulletedList)
        XCTAssertEqual(state("3. third", cursorAfter: "th").block, .numberedList)
        XCTAssertEqual(state("- [x] done", cursorAfter: "do").block, .task)
        XCTAssertEqual(state("> quoted words", cursorAfter: "quo").block, .quote)
        XCTAssertEqual(state("> - quoted item", cursorAfter: "quo").block, .bulletedList, "A quoted list item is a list.")
        XCTAssertEqual(state("| A | B |\n| --- | --- |\n| 1 | 2 |", cursorAfter: "| 1").block, .table)
        let kinds: [KeyboardBarBlockKind] = [.paragraph, .heading(level: 2), .bulletedList, .numberedList, .task, .quote, .table]
        XCTAssertEqual(kinds.map(\.systemImage), ["paragraphsign", nil, "list.bullet", "list.number", "checklist", "text.quote", "tablecells"])
        XCTAssertEqual(KeyboardBarBlockKind.heading(level: 2).title, "Heading 2")
    }

    /// Up and down move lines inside the note; left outdents an indented line; right indents a list item under the item above.
    func testTheLineMovesThatApplyAtTheCursor() {
        let text = "- one\n- two\n    - nested\nplain" as NSString
        func moves(at word: String) -> Set<TextMoveDirection> {
            KeyboardBarSelectionState.state(in: text, selection: NSRange(location: text.range(of: word).location, length: 0)).lineMoves
        }
        XCTAssertEqual(moves(at: "one"), [.down], "The first line moves only down and has no item above to go under.")
        XCTAssertEqual(moves(at: "two"), [.up, .down, .right])
        XCTAssertEqual(moves(at: "nested"), [.up, .down, .left], "Nested under two already: it outdents but goes no deeper.")
        XCTAssertEqual(moves(at: "plain"), [.up], "The last line, not a list item.")
    }

    func testThePanelsTakeTheKeyboardsHeightOrTheUprightKeyboardsWithoutOne() {
        func height(_ keyboardFrame: CGSize?, width: CGFloat = 402, isSideways: Bool = false) -> CGFloat {
            KeyboardPanelHeight.height(keyboardFrame: keyboardFrame, barHeight: 56, width: width, isSideways: isSideways)
        }
        let uprightKeyboard = CGSize(width: 402, height: 380), sidewaysKeyboard = CGSize(width: 874, height: 266)
        XCTAssertEqual(height(uprightKeyboard), 324)
        XCTAssertEqual(height(uprightKeyboard, width: 0), 324, "The bar has no width yet.")
        XCTAssertEqual(height(sidewaysKeyboard, width: 874, isSideways: true), 210, "A phone held sideways.")
        XCTAssertEqual(height(CGSize(width: 402, height: 56)), KeyboardPanelHeight.fallback, "A hardware keyboard shows only the bar.")
        XCTAssertEqual(height(nil), KeyboardPanelHeight.fallback)
        XCTAssertEqual(height(nil, width: 874, isSideways: true), KeyboardPanelHeight.sidewaysFallback)
        // Turned with a panel up, no keyboard is measured the new way round.
        XCTAssertEqual(height(uprightKeyboard, width: 874, isSideways: true), KeyboardPanelHeight.sidewaysFallback)
        XCTAssertEqual(height(sidewaysKeyboard), KeyboardPanelHeight.fallback)
    }

    // MARK: What the selection has

    func testMarksAppliedAtTheCursorAreFoundOnItsLine() {
        XCTAssertEqual(applied("one **bold** two", cursorAfter: "**bo"), [.bold])
        XCTAssertEqual(applied("one *it* two", cursorAfter: "*i"), [.italic])
        XCTAssertEqual(applied("***both*** two", cursorAfter: "***b"), [.bold, .italic])
        XCTAssertEqual(applied("~~gone~~ and ==lit==", cursorAfter: "==l"), [.highlight])
        XCTAssertEqual(applied("~~gone~~ and ==lit==", cursorAfter: "~~g"), [.strikethrough])
        XCTAssertEqual(applied("run `**not bold**` now", cursorAfter: "`**n"), [.code], "Marks inside code are text.")
        XCTAssertEqual(applied("sum $a*b$ here", cursorAfter: "$a*"), [.inlineMath])
        XCTAssertEqual(applied("**open but never closed", cursorAfter: "**op"), [], "An unclosed marker marks nothing.")
        XCTAssertEqual(applied("snake_case_name", cursorAfter: "snake_c"), [], "An underscore inside a word is not italic.")
        XCTAssertEqual(applied("**bold** after", cursorAfter: "**bold**"), [], "Right after the closing marker, typing is plain.")
        XCTAssertEqual(applied("\\*not italic\\*", cursorAfter: "\\*no"), [], "An escaped star is text.")
    }

    func testASelectionIsMarkedOnlyWhereTheWholeOfItIs() {
        let text = "plain **bold** plain" as NSString
        let inside = KeyboardBarSelectionState.state(in: text, selection: text.range(of: "bold"))
        XCTAssertEqual(inside.marks, [.bold])
        XCTAssertTrue(inside.hasSelection)
        let across = KeyboardBarSelectionState.state(in: text, selection: text.range(of: "plain **bold"))
        XCTAssertEqual(across.marks, [])
    }

    func testTheTextsColourAtTheCursorIsFoundOnItsLine() {
        let text = "Plain\nSome ~={#e93147}red=~ and ~={blue}named=~ words" as NSString
        func colour(after prefix: String, palette: [String: String] = [:]) -> String? {
            let location = text.range(of: prefix).location + (prefix as NSString).length
            return KeyboardBarSelectionState.state(in: text, selection: NSRange(location: location, length: 0), paletteHexByName: palette).textColorHex
        }
        XCTAssertEqual(colour(after: "}r"), "#e93147")
        XCTAssertNil(colour(after: "Pla"))
        XCTAssertNil(colour(after: "and "))
        XCTAssertNil(colour(after: "}na"), "An unknown name colours nothing.")
        XCTAssertEqual(colour(after: "}na", palette: ["blue": "#086ddd"]), "#086ddd")
    }

    func testTheLineGivesTheHeadingLevelAndTheList() {
        XCTAssertEqual(state("## Title", cursorAfter: "## T").headingLevel, 2)
        XCTAssertNil(state("#hashtag", cursorAfter: "#h").headingLevel, "A tag is not a heading.")
        XCTAssertEqual(state("- [ ] buy milk", cursorAfter: "buy").block, .task)
        XCTAssertEqual(state("12. twelfth", cursorAfter: "twe").block, .numberedList)
        XCTAssertEqual(state("  * nested", cursorAfter: "nes").block, .bulletedList)
    }

    /// A pasted data address or a long rule of `=` is one line of hundreds of thousands of characters:
    /// moving the cursor in it reads only the part near the cursor, once, so the bar does not stall typing.
    func testAVeryLongLineIsReadQuicklyAtEveryMove() {
        let runOfOneCharacter = String(repeating: "A", count: 200_000)
        let ruleOfEquals = String(repeating: "=", count: 200_000)
        let mixed = String(repeating: "**a** ==b== ~~c~~ `d` ", count: 9_000)
        for line in [runOfOneCharacter, ruleOfEquals, mixed] {
            let text = ("Before\n" + line + "\nAfter") as NSString
            let clock = ContinuousClock()
            let elapsed = clock.measure {
                for location in stride(from: 7, to: 7 + (line as NSString).length, by: 20_000) {
                    _ = KeyboardBarSelectionState.state(in: text, selection: NSRange(location: location, length: 0))
                }
            }
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            SharedRunner.assertWithinTimingBudget(seconds, isLessThan: 0.25, "Ten cursor moves in a line of \((line as NSString).length) characters")
        }
        let marked = ("x " + String(repeating: "A", count: 200_000) + " **bold** end") as NSString
        let insideBold = marked.range(of: "bold").location + 1
        XCTAssertEqual(KeyboardBarSelectionState.state(in: marked, selection: NSRange(location: insideBold, length: 0)).marks, [.bold],
                       "Near the cursor the marks are still read.")
    }

    func testATablesSourceIsParsedOnceWhileTheCursorMovesInsideIt() {
        let text = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |" as NSString
        let cache = KeyboardBarTableContextCache()
        let first = KeyboardBarTableContext.cell(at: text.range(of: "1").location, in: text, cache: cache)
        XCTAssertNotNil(cache.table(for: text as String), "The table read is kept.")
        let second = KeyboardBarTableContext.cell(at: text.range(of: "4").location, in: text, cache: cache)
        XCTAssertEqual(first?.position, TableCellPosition(row: 1, column: 0))
        XCTAssertEqual(second?.position, TableCellPosition(row: 2, column: 1))
        XCTAssertNil(cache.table(for: "| other |\n| --- |"), "Another table's source is read afresh.")
    }

    // MARK: Context

    func testALinkAtTheCursorIsFoundAndRemoveLinkKeepsItsWords() {
        let text = "See [[Recipes|my recipes]] and [the site](https://example.com) or https://example.com/a." as NSString
        let wikiLocation = text.range(of: "my rec").location
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: NSRange(location: wikiLocation, length: 0)).link,
                       .note(target: "Recipes", isWiki: true))
        let removedWiki = MarkdownEditing.removingLink(at: wikiLocation, in: text)
        XCTAssertEqual(removedWiki.map { edit in applying(edit, to: text) }, "See my recipes and [the site](https://example.com) or https://example.com/a.")
        let markdownLocation = text.range(of: "the si").location
        let removedMarkdown = MarkdownEditing.removingLink(at: markdownLocation, in: text)
        XCTAssertEqual(removedMarkdown.map { edit in applying(edit, to: text) }, "See [[Recipes|my recipes]] and the site or https://example.com/a.")
        XCTAssertNil(MarkdownEditing.removingLink(at: text.range(of: "example.com/a").location, in: text), "A bare address has no markup to drop.")
        let inCode = "`[[Not a link]]`" as NSString
        XCTAssertNil(KeyboardBarSelectionState.state(in: inCode, selection: NSRange(location: 4, length: 0)).link)
    }

    func testATableCellIsFoundAndItsCommandsEditTheTable() throws {
        let text = "Intro\n\n| Name | Size |\n| --- | --- |\n| Ant | 1 |\n| Bee | 2 |\n\nAfter" as NSString
        let cursor = NSRange(location: text.range(of: "Bee").location + 1, length: 0)
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: cursor).tableCell, TableCellPosition(row: 2, column: 0))
        let size = NSRange(location: text.range(of: "| 2").location + 2, length: 0)
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: size).tableCell, TableCellPosition(row: 2, column: 1))

        let addedRow = try XCTUnwrap(MarkdownEditing.edit(for: .tableCell(.addRowBelow), in: text, selection: cursor, indentUnit: "\t"))
        let afterAdding = applying(addedRow, to: text)
        XCTAssertTrue(afterAdding.hasSuffix("| Bee | 2 |\n|  |  |\n\nAfter") || afterAdding.contains("| Bee | 2 |\n|"), afterAdding)
        XCTAssertEqual(afterAdding.components(separatedBy: "\n").filter { line in line.hasPrefix("|") }.count, 5)
        XCTAssertTrue(afterAdding.hasPrefix("Intro\n\n| Name | Size |"))

        let deletedColumn = try XCTUnwrap(MarkdownEditing.edit(for: .tableCell(.deleteColumn), in: text, selection: size, indentUnit: "\t"))
        XCTAssertFalse(applying(deletedColumn, to: text).contains("Size"))
        XCTAssertNil(KeyboardBarSelectionState.state(in: text, selection: NSRange(location: 2, length: 0)).tableCell, "Outside the table: nothing.")
    }

    func testATableCommandInAWindowsNoteActsOnTheCursorsRow() throws {
        let text = "| A | B |\r\n| --- | --- |\r\n| 1 | 2 |\r\n| 3 | 4 |" as NSString
        let cursor = NSRange(location: text.range(of: "3").location, length: 0)
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: cursor).tableCell, TableCellPosition(row: 2, column: 0))
        let deleted = try XCTUnwrap(MarkdownEditing.edit(for: .tableCell(.deleteRow), in: text, selection: cursor, indentUnit: "\t"))
        XCTAssertEqual(applying(deleted, to: text), "| A | B |\r\n| --- | --- |\r\n| 1 | 2 |")
    }

    func testMovingARowTwiceMovesItTwoPlaces() throws {
        var text = "| A | B |\n| - | - |\n| 1 | long |\n| 2 | x |\n| 3 | y |" as NSString
        var cursor = NSRange(location: text.range(of: "1").location, length: 0)
        for _ in 0..<2 {
            let edit = try XCTUnwrap(MarkdownEditing.edit(for: .tableCell(.moveRowDown), in: text, selection: cursor, indentUnit: "\t"))
            text = applying(edit, to: text) as NSString
            cursor = edit.selectionAfter
        }
        XCTAssertEqual(text, "| A | B |\n| - | - |\n| 2 | x |\n| 3 | y |\n| 1 | long |")
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: cursor).tableCell, TableCellPosition(row: 3, column: 0), "The cursor goes with its row.")
        let moved = try XCTUnwrap(MarkdownEditing.edit(for: .tableCell(.moveColumnRight), in: text, selection: cursor, indentUnit: "\t"))
        XCTAssertEqual(KeyboardBarSelectionState.state(in: applying(moved, to: text) as NSString, selection: moved.selectionAfter).tableCell,
                       TableCellPosition(row: 3, column: 1))
    }

    // MARK: Templates

    func testInsertingATemplateWhileReadingSwitchesTheNoteToEditing() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            ".obsidian/templates.json": #"{"folder": "Templates"}"#,
            "Templates/Meeting.md": "## Agenda\n\n- first\n",
            "Welcome.md": "Welcome to the week\nSecond line",
        ])
        await workspace.open(try VaultPath("Welcome.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        session.selection = NSRange(location: 4, length: 0)
        session.viewMode = .reading
        await workspace.insertTemplate(try VaultPath("Templates/Meeting.md"), into: session)
        XCTAssertEqual(session.text, "Welcome to the week\nSecond line\n## Agenda\n\n- first\n",
                       "No cursor shows while reading: the template goes at the end, on a line of its own.")
        XCTAssertNotEqual(session.viewMode, .reading, "The inserted template is shown where it can be edited.")
    }

    func testATemplateWhosePropertiesCannotBeAddedSaysSo() async throws {
        let unreadableNote = "---\n- a list\n---\nText\n"
        let (workspace, _) = try await testBed.openedWorkspace(files: [
            ".obsidian/templates.json": #"{"folder": "Templates"}"#,
            "Templates/Lecture.md": "---\ncourse: Signals\n---\n## Summary\n",
            "Welcome.md": unreadableNote,
        ])
        await workspace.open(try VaultPath("Welcome.md"))
        let session = try XCTUnwrap(workspace.markdownSession)
        session.viewMode = .livePreview
        session.selection = NSRange(location: (unreadableNote as NSString).length, length: 0)
        await workspace.insertTemplate(try VaultPath("Templates/Lecture.md"), into: session)
        XCTAssertEqual(session.text, unreadableNote + "## Summary\n")
        XCTAssertEqual(workspace.errorMessage, TemplateInsertionProblem.notePropertiesUnreadable(leftOut: ["course"]).errorDescription)
    }

    // MARK: Helpers

    private func state(_ line: String, cursorAfter prefix: String) -> KeyboardBarSelectionState {
        let text = line as NSString
        let location = text.range(of: prefix).location + (prefix as NSString).length
        return KeyboardBarSelectionState.state(in: text, selection: NSRange(location: location, length: 0))
    }

    private func applied(_ line: String, cursorAfter prefix: String) -> Set<KeyboardBarMark> {
        state(line, cursorAfter: prefix).marks
    }

    private func applying(_ edit: MarkdownTextEdit, to text: NSString) -> String {
        text.replacingCharacters(in: edit.range, with: edit.replacement)
    }
}
