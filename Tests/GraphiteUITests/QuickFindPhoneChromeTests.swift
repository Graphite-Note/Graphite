/**
 * File: QuickFindPhoneChromeTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: The iPhone's find panel: the swipe down that closes it, the rows an opening list drops to fit, the commands listed
 *              first for what is in front, the panel that stays while a row's menu has the keyboard put away, the field's Return key,
 *              the row that searches inside the notes, and the Links sheet's tabs shown whole.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 29/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class QuickFindPhoneChromeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let testBed = WorkspaceModelTestBed()

    override func tearDown() async throws {
        testBed.tearDown()
    }

    private func command(_ identifier: String) -> PaletteCommand {
        PaletteCommand(id: identifier, title: identifier, systemImage: "circle") {}
    }

    // MARK: The way out

    func testASwipeDownClosesFromWhereItWasGoingNotWhereItStopped() {
        XCTAssertTrue(PaletteSwipeToClose.closes(translation: 120, velocity: 0), "A long pull closes.")
        XCTAssertTrue(PaletteSwipeToClose.closes(translation: 30, velocity: 1_500), "A quick flick closes though it moved little.")
        XCTAssertFalse(PaletteSwipeToClose.closes(translation: 40, velocity: 0), "A short slow pull keeps the panel.")
        XCTAssertFalse(PaletteSwipeToClose.closes(translation: 8, velocity: 5_000), "A finger that hardly moved is a tap.")
        XCTAssertFalse(PaletteSwipeToClose.closes(translation: -120, velocity: -2_000), "A swipe up does not close.")
        XCTAssertFalse(PaletteSwipeToClose.closes(translation: 60, velocity: -1_500), "A flick back up keeps it.")
    }

    func testThePanelFollowsTheFingerDownAndNeverUp() {
        XCTAssertEqual(PaletteSwipeToClose.followedOffset(translation: -40), 0)
        XCTAssertEqual(PaletteSwipeToClose.followedOffset(translation: 50), 50, accuracy: 1e-9)
        XCTAssertLessThan(PaletteSwipeToClose.followedOffset(translation: 400), 400)
    }

    func testThePanelStaysWhileARowsMenuPutsTheKeyboardAway() {
        let aboveTheKeyboard = CGSize(width: 390, height: 420)
        let wholeScreen = CGSize(width: 390, height: 756)
        func kept(from previousSize: CGSize?, to size: CGSize, isFieldFocused: Bool = true) -> CGFloat? {
            PaletteKeptWithoutKeyboard.keyboardHeightToKeep(from: previousSize, to: size, isFieldFocused: isFieldFocused)
        }
        XCTAssertEqual(kept(from: aboveTheKeyboard, to: wholeScreen), 336, "The field still has the focus: the keyboard comes back.")
        XCTAssertNil(kept(from: aboveTheKeyboard, to: wholeScreen, isFieldFocused: false), "The keyboard was put away for good.")
        XCTAssertNil(kept(from: wholeScreen, to: aboveTheKeyboard), "The keyboard came.")
        XCTAssertNil(kept(from: aboveTheKeyboard, to: CGSize(width: 390, height: 464)), "Only the row of suggestions went.")
        XCTAssertNil(kept(from: aboveTheKeyboard, to: CGSize(width: 844, height: 756)), "The window has another width.")
        XCTAssertNil(kept(from: nil, to: wholeScreen), "The palette opens.")
    }

    // MARK: Fitting the opening list

    func testAListThatOverflowsDropsAtLeastOneRowAndNeverTheLastOne() {
        XCTAssertEqual(PalettePhoneLayout.rowsToDrop(contentHeight: 300, maximumHeight: 300, rowCount: 6), 0)
        XCTAssertEqual(PalettePhoneLayout.rowsToDrop(contentHeight: 310, maximumHeight: 300, rowCount: 6), 1, "A little over still drops one.")
        XCTAssertEqual(PalettePhoneLayout.rowsToDrop(contentHeight: 600, maximumHeight: 300, rowCount: 6), 3)
        XCTAssertEqual(PalettePhoneLayout.rowsToDrop(contentHeight: 900, maximumHeight: 50, rowCount: 3), 2, "One row always stays.")
        XCTAssertEqual(PalettePhoneLayout.rowsToDrop(contentHeight: 900, maximumHeight: 50, rowCount: 1), 0)
    }

    // MARK: The commands for what is in front

    private var mixedCommands: [PaletteCommand] {
        ["filter-files", "collapse-folders", "vaults", "new-note", "settings", "toggle-reading", "export-pdf", "find-in-note", "move", "rename"].map(command)
    }

    func testWithANoteOpenItsOwnCommandsComeBeforeTheFileListsBeforeAnythingIsTyped() {
        let ordered = PaletteRanking.orderedCommands(mixedCommands, matching: "", legacyRecentIdentifiers: [], frecency: Frecency(), at: now, context: .document)
        let identifiers = ordered.map(\.command.id)
        XCTAssertEqual(Array(identifiers.prefix(4)), ["find-in-note", "export-pdf", "move", "rename"])
        XCTAssertEqual(Array(identifiers.suffix(3)), ["filter-files", "collapse-folders", "vaults"])
        XCTAssertEqual(identifiers.count, mixedCommands.count)
    }

    func testWithTheFileListInFrontItsCommandsComeFirst() {
        let ordered = PaletteRanking.orderedCommands(mixedCommands, matching: "", legacyRecentIdentifiers: [], frecency: Frecency(), at: now, context: .fileList)
        XCTAssertEqual(Array(ordered.map(\.command.id).prefix(3)), ["filter-files", "collapse-folders", "vaults"])
    }

    func testUseOrdersWithinEachGroupAndNeverLiftsACommandOverItsGroup() {
        var frecency = Frecency()
        for _ in 0..<5 { frecency.record("vaults", at: now) }
        frecency.record("rename", at: now)
        let ordered = PaletteRanking.orderedCommands(mixedCommands, matching: "", legacyRecentIdentifiers: [], frecency: frecency, at: now, context: .document)
        let identifiers = ordered.map(\.command.id)
        XCTAssertEqual(identifiers.first, "rename", "The note's command used most leads its group.")
        XCTAssertLessThan(try XCTUnwrap(identifiers.firstIndex(of: "move")), try XCTUnwrap(identifiers.firstIndex(of: "vaults")))
        XCTAssertEqual(identifiers.firstIndex(of: "vaults"), identifiers.count - 3, "Used most of the file list's, it leads those.")
    }

    func testATypedQueryRanksAsBeforeWhateverIsInFront() {
        let withContext = PaletteRanking.orderedCommands(mixedCommands, matching: "mov", legacyRecentIdentifiers: [], frecency: Frecency(), at: now, context: .fileList)
        let without = PaletteRanking.orderedCommands(mixedCommands, matching: "mov", legacyRecentIdentifiers: [], frecency: Frecency(), at: now)
        XCTAssertEqual(withContext.map(\.command.id), without.map(\.command.id))
    }

    // MARK: Export as PDF in the palette

    func testThePaletteListsExportAsPdfAndPrintOnlyWithANoteInFrontAndAnExportAction() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "# Note\n"])
        let action = NotePDFExportAction { _, _ in }
        let shortcuts = workspace.keyboardShortcuts
        let listed = NotePDFPaletteCommands<EmptyView>.commands(hasNoteInFront: true, export: action, shortcuts: shortcuts)
        XCTAssertEqual(listed.map(\.id), ["export-pdf", "print-file"])
        XCTAssertTrue(NotePDFPaletteCommands<EmptyView>.commands(hasNoteInFront: false, export: action, shortcuts: shortcuts).isEmpty)
        XCTAssertTrue(NotePDFPaletteCommands<EmptyView>.commands(hasNoteInFront: true, export: nil, shortcuts: shortcuts).isEmpty,
                      "Outside the export's scope the commands are not listed.")
        XCTAssertEqual(PhoneCommandWording.title(forCommand: "export-pdf", currently: listed[0].title), "Export as PDF")
    }

    // MARK: Return

    func testReturnInThePhonesFieldIsTheLineBreakItAddsAndAPasteIsNot() {
        XCTAssertTrue(PaletteReturnKey.isPressed(turning: "", into: "\n"))
        XCTAssertTrue(PaletteReturnKey.isPressed(turning: "bread", into: "bread\n"))
        XCTAssertTrue(PaletteReturnKey.isPressed(turning: "bread", into: "br\nead"), "The cursor was inside the word.")
        XCTAssertTrue(PaletteReturnKey.isPressed(turning: "white bread", into: "white \n"), "The second word was selected.")
        XCTAssertFalse(PaletteReturnKey.isPressed(turning: "bread", into: "breads"))
        XCTAssertFalse(PaletteReturnKey.isPressed(turning: "br", into: "br\nead"), "Pasted text.")
        XCTAssertFalse(PaletteReturnKey.isPressed(turning: "", into: "one\ntwo\n"))
        XCTAssertEqual(PaletteReturnKey.onOneLine("one\ntwo\r\n"), "one two")
        XCTAssertEqual(PaletteReturnKey.onOneLine("one "), "one ")
    }

    // MARK: Search inside notes

    func testTheLastRowSearchesInsideTheNotesForTheTypedWords() async throws {
        let (workspace, _) = try await testBed.openedWorkspace(files: ["Note.md": "# Note\n"])
        let switcher = QuickSwitcher(workspace: workspace, phone: nil, close: {})
        let item = switcher.searchInsideNotesItem(for: "  bread ")
        XCTAssertEqual(item.title, "Search inside notes for “bread”")
        let requestsBefore = workspace.searchFocusRequest
        item.run()
        XCTAssertEqual(workspace.sidebarSearch.query, "bread")
        XCTAssertEqual(workspace.searchFocusRequest, requestsBefore + 1)
    }

    // MARK: The Links sheet's tabs

    func testATabClearOfTheFadesNeedsNoScrollAndOneUnderThemDoes() {
        func needsScroll(_ frame: CGRect, offset: CGFloat = 0) -> Bool {
            NoteLinksInspectorTabsReveal.needsScroll(tabFrame: frame, offset: offset, viewportWidth: 300, fadeWidth: 28)
        }
        XCTAssertFalse(needsScroll(CGRect(x: 10, y: 0, width: 90, height: 44)), "The first tab at the row's start.")
        XCTAssertFalse(needsScroll(CGRect(x: 106, y: 0, width: 100, height: 44)), "Backlinks, second, whole.")
        XCTAssertTrue(needsScroll(CGRect(x: 250, y: 0, width: 90, height: 44)), "A tab under the right fade.")
        XCTAssertTrue(needsScroll(CGRect(x: 100, y: 0, width: 90, height: 44), offset: 90), "A tab under the left fade once scrolled.")
        XCTAssertFalse(needsScroll(CGRect(x: 130, y: 0, width: 90, height: 44), offset: 90))
        XCTAssertFalse(NoteLinksInspectorTabsReveal.needsScroll(tabFrame: .zero, offset: 0, viewportWidth: 300, fadeWidth: 28), "Before anything is measured.")
    }
}
