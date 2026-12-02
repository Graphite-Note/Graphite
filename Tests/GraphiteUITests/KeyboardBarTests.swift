/**
 * File: KeyboardBarTests.swift
 * ----------------------------
 * Layer: Tests
 * Description: The iPhone keyboard bar's logic: the buttons a person chooses and orders, what it marks as applied at
 *              the selection, its context (a list, a table's cell, a link) and the context's edits.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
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

    // MARK: The chosen buttons

    /// The iPhone review of 2026-12-02: a checklist, among the things most often added, was on the second page while Redo
    /// was on the first. Redo is a long press on Undo now, and on the second page; Link to Note is in Add too.
    func testTheStandardBarShowsEveryButtonWithUndoAndChecklistInTheFirstFive() {
        let layout = KeyboardBarLayout.standard
        XCTAssertEqual(layout.shownItems, KeyboardBarItem.allCases)
        XCTAssertEqual(Array(layout.shownItems.prefix(5)), [.undo, .heading, .bold, .italic, .task])
        XCTAssertEqual(Array(layout.shownItems.dropFirst(5).prefix(4)), [.linkToNote, .bulletedList, .numberedList, .redo])
        XCTAssertTrue(layout.hiddenItems.isEmpty)
    }

    func testMovingHidingAndShowingKeepsEveryOtherButtonInItsOrder() {
        var layout = KeyboardBarLayout.standard
        layout.move(fromOffsets: IndexSet(integer: 4), toOffset: 0)
        XCTAssertEqual(Array(layout.shownItems.prefix(3)), [.task, .undo, .heading])
        layout.hide(.undo)
        layout.hide(.redo)
        XCTAssertEqual(Array(layout.shownItems.prefix(3)), [.task, .heading, .bold])
        XCTAssertEqual(layout.hiddenItems, [.undo, .redo])
        layout.show(.redo)
        XCTAssertEqual(layout.shownItems.last, .redo, "A button shown again goes at the end, where it moves no other.")
        layout.show(.redo)
        XCTAssertEqual(layout.shownItems.filter { item in item == .redo }.count, 1)
    }

    func testTheStoredChoiceComesBackAndButtonsAddedLaterAreShownAtTheEnd() throws {
        let suiteName = "KeyboardBarTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let preferences = KeyboardBarPreferences(defaults: defaults)
        XCTAssertEqual(preferences.layout, .standard, "Nothing stored: the standard bar.")
        preferences.layout = KeyboardBarLayout(shownItems: [.bold, .italic, .task])
        XCTAssertEqual(KeyboardBarPreferences(defaults: defaults).layout.shownItems, [.bold, .italic, .task])

        let restored = KeyboardBarLayout(storedShownItems: ["italic", "noLongerKnown", "bold"], storedHiddenItems: ["undo"])
        XCTAssertEqual(Array(restored.shownItems.prefix(2)), [.italic, .bold])
        XCTAssertFalse(restored.shownItems.contains(.undo), "Hidden stays hidden.")
        XCTAssertTrue(restored.shownItems.contains(.redo), "A button neither shown nor hidden is new, and shown.")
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
        XCTAssertEqual(inside.appliedItems, [.bold])
        let across = KeyboardBarSelectionState.state(in: text, selection: text.range(of: "plain **bold"))
        XCTAssertEqual(across.appliedItems, [])
    }

    func testTheLineGivesTheHeadingLevelAndTheList() {
        XCTAssertEqual(state("## Title", cursorAfter: "## T").headingLevel, 2)
        XCTAssertNil(state("#hashtag", cursorAfter: "#h").headingLevel, "A tag is not a heading.")
        XCTAssertEqual(state("- [ ] buy milk", cursorAfter: "buy").appliedItems, [.task])
        XCTAssertEqual(state("12. twelfth", cursorAfter: "twe").appliedItems, [.numberedList])
        XCTAssertEqual(state("  * nested", cursorAfter: "nes").appliedItems, [.bulletedList])
        XCTAssertEqual(state("- [ ] buy milk", cursorAfter: "buy").context, .list)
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
        XCTAssertEqual(KeyboardBarSelectionState.state(in: marked, selection: NSRange(location: insideBold, length: 0)).appliedItems, [.bold],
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

    func testALinkAtTheCursorIsTheContextAndRemoveLinkKeepsItsWords() {
        let text = "See [[Recipes|my recipes]] and [the site](https://example.com) or https://example.com/a." as NSString
        let wikiLocation = text.range(of: "my rec").location
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: NSRange(location: wikiLocation, length: 0)).context,
                       .link(.note(target: "Recipes", isWiki: true)))
        let removedWiki = MarkdownEditing.removingLink(at: wikiLocation, in: text)
        XCTAssertEqual(removedWiki.map { edit in applying(edit, to: text) }, "See my recipes and [the site](https://example.com) or https://example.com/a.")
        let markdownLocation = text.range(of: "the si").location
        let removedMarkdown = MarkdownEditing.removingLink(at: markdownLocation, in: text)
        XCTAssertEqual(removedMarkdown.map { edit in applying(edit, to: text) }, "See [[Recipes|my recipes]] and the site or https://example.com/a.")
        XCTAssertNil(MarkdownEditing.removingLink(at: text.range(of: "example.com/a").location, in: text), "A bare address has no markup to drop.")
        let inCode = "`[[Not a link]]`" as NSString
        XCTAssertNil(KeyboardBarSelectionState.state(in: inCode, selection: NSRange(location: 4, length: 0)).context)
    }

    func testATableCellIsTheContextAndItsCommandsEditTheTable() throws {
        let text = "Intro\n\n| Name | Size |\n| --- | --- |\n| Ant | 1 |\n| Bee | 2 |\n\nAfter" as NSString
        let cursor = NSRange(location: text.range(of: "Bee").location + 1, length: 0)
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: cursor).context, .table(TableCellPosition(row: 2, column: 0)))
        let size = NSRange(location: text.range(of: "| 2").location + 2, length: 0)
        XCTAssertEqual(KeyboardBarSelectionState.state(in: text, selection: size).context, .table(TableCellPosition(row: 2, column: 1)))

        let addedRow = try XCTUnwrap(MarkdownEditing.edit(for: .tableCell(.addRowBelow), in: text, selection: cursor, indentUnit: "\t"))
        let afterAdding = applying(addedRow, to: text)
        XCTAssertTrue(afterAdding.hasSuffix("| Bee | 2 |\n|  |  |\n\nAfter") || afterAdding.contains("| Bee | 2 |\n|"), afterAdding)
        XCTAssertEqual(afterAdding.components(separatedBy: "\n").filter { line in line.hasPrefix("|") }.count, 5)
        XCTAssertTrue(afterAdding.hasPrefix("Intro\n\n| Name | Size |"))

        let deletedColumn = try XCTUnwrap(MarkdownEditing.edit(for: .tableCell(.deleteColumn), in: text, selection: size, indentUnit: "\t"))
        XCTAssertFalse(applying(deletedColumn, to: text).contains("Size"))
        XCTAssertNil(KeyboardBarSelectionState.state(in: text, selection: NSRange(location: 2, length: 0)).context, "Outside the table: nothing.")
    }

    func testRowSnappingRestsOnAButtonEdgeAndReachesTheEnd() {
        let edges: [CGFloat] = [0, 44, 88, 132, 176]
        XCTAssertEqual(KeyboardBarRowSnapping.restingOffset(for: 50, buttonEdges: edges, maximumOffset: 120), 44)
        XCTAssertEqual(KeyboardBarRowSnapping.restingOffset(for: 70, buttonEdges: edges, maximumOffset: 120), 88)
        XCTAssertEqual(KeyboardBarRowSnapping.restingOffset(for: 119.5, buttonEdges: edges, maximumOffset: 120), 120, "The end is a resting place.")
        XCTAssertEqual(KeyboardBarRowSnapping.restingOffset(for: -20, buttonEdges: edges, maximumOffset: 120), 0)
    }

    func testFloatingUndoAndRedoShowOnlyWhileEditingWithTheKeyboardHiddenOnAPhone() {
        XCTAssertTrue(FloatingUndoRedoVisibility.isShown(isPhone: true, isCompactWidth: true, isEditing: true, isKeyboardShown: false,
                                                         canUndo: true, canRedo: false))
        XCTAssertFalse(FloatingUndoRedoVisibility.isShown(isPhone: true, isCompactWidth: true, isEditing: true, isKeyboardShown: true,
                                                          canUndo: true, canRedo: true), "With the keyboard up they are in its bar.")
        XCTAssertFalse(FloatingUndoRedoVisibility.isShown(isPhone: true, isCompactWidth: true, isEditing: false, isKeyboardShown: false,
                                                          canUndo: true, canRedo: true), "Reading edits nothing.")
        XCTAssertFalse(FloatingUndoRedoVisibility.isShown(isPhone: true, isCompactWidth: true, isEditing: true, isKeyboardShown: false,
                                                          canUndo: false, canRedo: false), "Nothing to undo: nothing shown.")
        XCTAssertFalse(FloatingUndoRedoVisibility.isShown(isPhone: false, isCompactWidth: true, isEditing: true, isKeyboardShown: false,
                                                          canUndo: true, canRedo: true), "The iPad keeps them in its toolbar.")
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

    // MARK: Helpers

    private func state(_ line: String, cursorAfter prefix: String) -> KeyboardBarSelectionState {
        let text = line as NSString
        let location = text.range(of: prefix).location + (prefix as NSString).length
        return KeyboardBarSelectionState.state(in: text, selection: NSRange(location: location, length: 0))
    }

    private func applied(_ line: String, cursorAfter prefix: String) -> Set<KeyboardBarItem> {
        state(line, cursorAfter: prefix).appliedItems
    }

    private func applying(_ edit: MarkdownTextEdit, to text: NSString) -> String {
        text.replacingCharacters(in: edit.range, with: edit.replacement)
    }
}
