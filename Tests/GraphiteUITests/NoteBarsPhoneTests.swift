/**
 * File: NoteBarsPhoneTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: The note's bars on the iPhone after the review of 2026-12-02: where the navigation bar's Add adds in each
 *              view, the note menu's Add Property title, and a base named without its extension.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 02/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class NoteBarsPhoneTests: XCTestCase {
    // MARK: Add in every view

    func testTheBarsAddAddsAtTheCursorOnceThereIsOneElseAtTheEnd() {
        XCTAssertEqual(NoteBarAddPlace.place(viewMode: .reading, isTyping: false, hasPlacedCursor: true), .endAfterSwitchingToEditing,
                       "Reading shows no cursor: the note switches to editing, with what is added at its end.")
        for mode in [NoteViewMode.livePreview, .source] {
            XCTAssertEqual(NoteBarAddPlace.place(viewMode: mode, isTyping: true, hasPlacedCursor: false), .cursor, "\(mode): typing")
            XCTAssertEqual(NoteBarAddPlace.place(viewMode: mode, isTyping: false, hasPlacedCursor: true), .cursor,
                           "\(mode): the keyboard down, the cursor put in the note before")
            XCTAssertEqual(NoteBarAddPlace.place(viewMode: mode, isTyping: false, hasPlacedCursor: false), .end,
                           "\(mode): no cursor yet, as a note just opened")
        }
    }

    // MARK: The note menu

    /// "Add Property" broke as "Add Proper-ty" under its symbol in the menu's row of three, and "Bookmark" as "Book-mark" at XXL.
    func testAddPropertyFitsTheRowOfThreeAndIsNamedInFullWhereItIsARowOfItsOwn() {
        let title = PhoneNoteMenuRowTitle.addProperty
        XCTAssertEqual(title.title(isInRowOfThree: true), "Property")
        XCTAssertFalse(title.shown.contains(" "), "One word under the symbol.")
        XCTAssertLessThanOrEqual(title.shown.count, "Bookmark".count, "No longer than the row's other words.")
        XCTAssertEqual(title.title(isInRowOfThree: false), "Add Property", "Listed as a row of its own, it says what it does.")
        XCTAssertEqual(title.spoken, "Add Property", "VoiceOver reads the full name.")
    }

    /// "Bookmarked" broke as "Book-marked" at XL: a bookmarked note's button keeps the word, its symbol filled.
    func testABookmarkedNoteKeepsTheWordBookmarkUnderItsSymbol() {
        XCTAssertEqual(PhoneNoteMenuRowTitle.removeBookmark.title(isInRowOfThree: true), "Bookmark")
        XCTAssertEqual(PhoneNoteMenuRowTitle.removeBookmark.title(isInRowOfThree: false), "Remove Bookmark")
        XCTAssertEqual(PhoneNoteMenuRowTitle.removeBookmark.spoken, "Remove Bookmark")
        XCTAssertEqual(PhoneNoteMenuRowTitle.bookmark.title(isInRowOfThree: false), "Bookmark")
    }

    func testTheRowsOfThreeBecomeRowsOfTheirOwnFromXXLUp() {
        for size in [DynamicTypeSize.xSmall, .large, .xLarge] {
            XCTAssertTrue(PhoneNoteMenuRowTitle.fitsRowOfThree(at: size), "\(size)")
        }
        for size in [DynamicTypeSize.xxLarge, .xxxLarge, .accessibility1, .accessibility5] {
            XCTAssertFalse(PhoneNoteMenuRowTitle.fitsRowOfThree(at: size), "\(size)")
        }
    }

    // MARK: The title

    func testThePhoneNamesABaseWithoutItsExtensionAsItNamesANote() throws {
        let base = try VaultPath("Everyday/Reading list.base")
        XCTAssertEqual(DocumentTitle.compactTitle("Reading list.base", openFile: base, noteNamedInItsText: nil, isPhone: true), "Reading list")
        XCTAssertEqual(DocumentTitle.compactTitle("Reading list.base", openFile: base, noteNamedInItsText: nil, isPhone: false),
                       "Reading list.base", "An iPad window as narrow as a phone keeps the name as the file list writes it.")
        let note = try VaultPath("Everyday/Reading list.md")
        XCTAssertEqual(DocumentTitle.compactTitle("Reading list.base", openFile: base, noteNamedInItsText: note, isPhone: true), "Reading list",
                       "Another note named in its text does not empty the base's title.")
    }
}
