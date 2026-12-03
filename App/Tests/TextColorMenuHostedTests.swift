/**
 * File: TextColorMenuHostedTests.swift
 * ------------------------------------
 * Layer: Tests
 * Description: The iPhone's text colour menus: Color in the edit menu's Format right after Highlight, the same menu as the
 *              Aa panel's colour dot, Other Color… for any colour once, Add to Favorites for a colour the list has not.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

#if os(iOS)
import GraphiteCore
import UIKit
import XCTest
@testable import GraphiteUI

@MainActor
final class TextColorMenuHostedTests: XCTestCase {
    private let palette = [PaletteColor(name: "red", hex: "#e93147"), PaletteColor(name: "blue", hex: "#086ddd")]

    private final class Record {
        var applied: [String] = []
        var removed = 0
        var picked: [String?] = []
        var favorites: [String] = []
    }

    private func actions(_ record: Record, addsFavorites: Bool = true) -> TextColorMenu.Actions {
        TextColorMenu.Actions(apply: { hex in record.applied.append(hex) }, remove: { record.removed += 1 },
                              pickOtherColor: { hex in record.picked.append(hex) },
                              addToFavorites: addsFavorites ? { hex in record.favorites.append(hex) } : nil)
    }

    private func flattened(_ elements: [UIMenuElement]) -> [UIMenuElement] {
        elements.flatMap { element -> [UIMenuElement] in
            guard let menu = element as? UIMenu, menu.options.contains(.displayInline) else { return [element] }
            return flattened(menu.children)
        }
    }

    private func action(_ title: String, in elements: [UIMenuElement]) throws -> UIAction {
        try XCTUnwrap(flattened(elements).compactMap { element in element as? UIAction }.first { action in action.title == title }, title)
    }

    // Reported 2026-12-03 from an iPhone: the edit menu's Format had Bold to Math and no colour, "but a lot is not" missing.
    func testTheEditMenusFormatHasColorRightAfterHighlight() throws {
        let colorMenu = PhoneEditMenuFormat.colorMenu(colors: palette, appliedHex: nil, actions: actions(Record()))
        let format = PhoneEditMenuFormat.formatMenu(state: .empty, textColor: colorMenu) { _ in }
        let titles = format.children.map(\.title)
        XCTAssertEqual(Array(titles.prefix(7)), ["Bold", "Italic", "Strikethrough", "Highlight", "Color", "Code", "Math"])
        XCTAssertNil(PhoneEditMenuFormat.colorMenu(colors: [], appliedHex: nil, actions: actions(Record())), "No Color while Colors is off.")
        XCTAssertFalse(PhoneEditMenuFormat.formatMenu(state: .empty) { _ in }.children.map(\.title).contains("Color"))
    }

    func testTheEditMenuShowsColorOnceInFormatNotAgainAtItsEnd() {
        let laterColor = UIMenu(title: "Color", children: [UIAction(title: "Red") { _ in }])
        let laterFormat = UIMenu(title: "Format", children: [UIAction(title: "Bold") { _ in }])
        let paragraph = UIMenu(title: "Paragraph", children: [UIAction(title: "Heading 1") { _ in }])
        let colorMenu = PhoneEditMenuFormat.colorMenu(colors: palette, appliedHex: nil, actions: actions(Record()))
        let elements = PhoneEditMenuFormat.arranged(suggestedActions: [], extraItems: [laterColor, laterFormat, paragraph], state: .empty,
                                                    textColor: colorMenu) { _ in }
        XCTAssertEqual(elements.map(\.title), ["Format", "Paragraph"])
    }

    func testTheMenuListsTheColoursThenOtherColorAndRemove() throws {
        let record = Record()
        let elements = TextColorMenu.elements(colors: palette, checkedHex: "#086DDD", appliedHex: "#086ddd", actions: actions(record))
        XCTAssertEqual(flattened(elements).map(\.title), ["Red", "Blue", "Other Color…", "Remove Color"],
                       "A colour of the list is not offered to the list again.")
        XCTAssertEqual(try action("Blue", in: elements).state, .on, "The text's colour is ticked, however its hex is written.")
        XCTAssertEqual(try action("Red", in: elements).state, .off)

        try action("Red", in: elements).performWithSender(nil, target: nil)
        try action("Other Color…", in: elements).performWithSender(nil, target: nil)
        try action("Remove Color", in: elements).performWithSender(nil, target: nil)
        XCTAssertEqual(record.applied, ["#e93147"])
        XCTAssertEqual(record.picked, ["#086ddd"], "The picker starts at the text's colour.")
        XCTAssertEqual(record.removed, 1)
    }

    func testAColourPickedOnceIsOfferedForTheFavorites() throws {
        let record = Record()
        let elements = TextColorMenu.elements(colors: palette, checkedHex: "#3a7bd5", appliedHex: "#3a7bd5", actions: actions(record))
        XCTAssertEqual(flattened(elements).map(\.title), ["Red", "Blue", "Other Color…", "Add to Favorites", "Remove Color"])
        try action("Add to Favorites", in: elements).performWithSender(nil, target: nil)
        XCTAssertEqual(record.favorites, ["#3a7bd5"])
        XCTAssertFalse(flattened(TextColorMenu.elements(colors: palette, checkedHex: nil, appliedHex: "#3a7bd5", actions: actions(record, addsFavorites: false)))
                        .map(\.title).contains("Add to Favorites"), "Not where the favorites cannot be changed.")
    }

    func testRemoveColorIsFadedOnTextWithoutAColour() throws {
        let elements = TextColorMenu.elements(colors: palette, checkedHex: "#e93147", appliedHex: nil, actions: actions(Record()))
        XCTAssertTrue(try action("Remove Color", in: elements).attributes.contains(.disabled))
        XCTAssertFalse(flattened(elements).map(\.title).contains("Add to Favorites"))
    }

    func testAddingAFavoriteKeepsItsHexUnderANewName() {
        let added = FavoriteColorEditing.adding(hex: "#3A7BD5", to: palette)
        XCTAssertEqual(added.count, 3)
        XCTAssertEqual(added.last?.hex, "#3a7bd5")
        XCTAssertFalse(palette.map(\.name).contains(added.last?.name ?? "red"))
        XCTAssertEqual(FavoriteColorEditing.adding(hex: "#086DDD", to: palette).count, 2, "A colour the list has is not added twice.")
    }

    func testTheSelectionsOwnColourIsFoundForAnyHex() {
        let state = KeyboardBarSelectionState.state(in: "Some ~={#3a7bd5}words=~ here" as NSString, selection: NSRange(location: 16, length: 5))
        XCTAssertEqual(state.textColorHex.flatMap(TextColorMarkup.canonicalHex), "#3a7bd5")
    }
}
#endif
