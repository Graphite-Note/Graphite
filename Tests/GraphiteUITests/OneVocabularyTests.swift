/**
 * File: OneVocabularyTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: One name for one thing on the iPhone: the Add and Insert menus' names, the favourite colors' names (a hue's
 *              name for one that has none), Format › Color's entries, Settings' name for the feature switches, and the
 *              palette opened from a note listing the note's commands first.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
 */

import SwiftUI
import XCTest
@testable import GraphiteUI

@MainActor
final class OneVocabularyTests: XCTestCase {
    // MARK: Add and Insert

    func testOnAPhoneTheInsertMenuNamesItsEntriesAsTheAddMenuDoes() {
        for entry in NoteAddMenuEntry.allCases {
            XCTAssertEqual(entry.insertMenuTitle(on: .phone), entry.title, "\(entry)")
        }
        XCTAssertEqual(NoteAddMenuEntry.photos.insertMenuTitle(on: .phone), "Photos")
        XCTAssertEqual(NoteAddMenuEntry.files.insertMenuTitle(on: .phone), "Files")
        XCTAssertEqual(NoteAddMenuEntry.drawing.insertMenuTitle(on: .phone), "Drawing")
    }

    func testTheIPadAndTheMacKeepTheirInsertMenusOwnNames() {
        for device in [SettingsDevice.pad, .mac] {
            XCTAssertEqual(NoteAddMenuEntry.photos.insertMenuTitle(on: device), "Photo Library…")
            XCTAssertEqual(NoteAddMenuEntry.files.insertMenuTitle(on: device), "Attachment…")
            XCTAssertEqual(NoteAddMenuEntry.drawing.insertMenuTitle(on: device), "Draw")
        }
    }

    func testTheSlashListLeavesOutTheInsertItemsTheAddEntriesStandInForUnderEitherName() {
        let replaced = NoteAddMenuEntry.insertMenuTitlesReplacedOnThePhone
        for title in ["Photos", "Photo Library…", "Files", "Attachment…", "Drawing", "Draw", "Table"] {
            XCTAssertTrue(replaced.contains(title), title)
        }
    }

    // MARK: Colors

    func testAColorWithAProperNameIsShownInTitleCaseAndOneWithoutAHueName() {
        XCTAssertEqual(PaletteColor(name: "red", hex: "#e93147").displayName, "Red")
        XCTAssertEqual(PaletteColor(name: "color-9", hex: "#12b5a8").displayName, "Teal")
        XCTAssertEqual(PaletteColor(name: "", hex: "#3a7bd5").displayName, "Blue")
        XCTAssertEqual(PaletteColor(name: "color-12", hex: "#888888").displayName, "Gray")
        XCTAssertEqual(PaletteColor(name: "color-2", hex: "#8b4513").displayName, "Brown")
        XCTAssertEqual(PaletteColor(name: "colorful", hex: "#12b5a8").displayName, "Colorful", "Only color- and a number is generated.")
    }

    func testTheStoredNameOfAnUnnamedColorIsUntouched() {
        let color = PaletteColor(name: "color-9", hex: "#12b5a8")
        XCTAssertTrue(color.isUnnamed)
        XCTAssertEqual(color.name, "color-9")
        XCTAssertEqual(PaletteColorNames.unusedName(in: [color]), "color-2", "New names keep their format.")
    }

    func testHueNamesCoverTheWheel() {
        let expected: [(String, String)] = [("#ff0000", "Red"), ("#ff8000", "Orange"), ("#ffd400", "Yellow"), ("#00c000", "Green"), ("#00c8c8", "Teal"),
                                           ("#0050ff", "Blue"), ("#8000ff", "Purple"), ("#ff40a0", "Pink"), ("#000000", "Black"), ("#ffffff", "White"),
                                           ("#777777", "Gray")]
        for (hex, name) in expected { XCTAssertEqual(PaletteColorHue.name(forHex: hex), name, hex) }
    }

    func testFormatColorListsTheFavoritesInTitleCaseWithTheirSwatches() {
        let palette = [PaletteColor(name: "red", hex: "#e93147"), PaletteColor(name: "color-9", hex: "#12b5a8")]
        let menuActions = EditorContextMenuActions(run: { _ in }, noteState: { ("" as NSString, NSRange(location: 0, length: 0)) }, apply: { _ in },
                                                   insertBlock: { _ in }, colors: palette, insertColor: { _, _ in }, linkToNote: {}, template: nil)
        let entries = EditorContextMenuContent.formatMenuEntries(actions: menuActions)
        guard let colorMenu = entries.flatMap({ entry -> [EditorContextMenuEntry] in
            if case .group(let group) = entry.content { return group }
            return [entry]
        }).first(where: { entry in entry.title == "Color" }), case .submenu(let colorEntries) = colorMenu.content else {
            return XCTFail("Format has a Color menu.")
        }
        XCTAssertEqual(colorEntries.map(\.title), ["Red", "Teal"])
        XCTAssertEqual(colorEntries.map(\.swatchHex), ["#e93147", "#12b5a8"])
    }

    // MARK: Settings and the palette

    func testSettingsNamesTheFeatureSwitchesPlainlyOnAPhone() {
        XCTAssertEqual(SettingsDevice.phone.corePluginsName, "Features")
        XCTAssertEqual(SettingsDevice.pad.corePluginsName, "Core Plugins")
        XCTAssertEqual(SettingsDevice.mac.corePluginsName, "Core Plugins")
    }

    func testTheNoteOpeningViewIsExplainedInPlainWords() {
        let words = NoteOpeningViewPicker.explanation
        XCTAssertTrue(words.contains("Reading"))
        XCTAssertTrue(words.contains("Live Preview"))
        XCTAssertTrue(words.contains("Source"))
        XCTAssertTrue(words.contains("plain text"))
    }

    /// The keyboard bar's ⌘ opens the palette from a note: with the document's context its commands come before the file list's.
    func testThePaletteOpenedFromANoteListsTheNotesCommandsFirst() {
        let commands = ["filter-files", "find-in-note", "collapse-folders", "export-pdf", "new-folder", "rename"].map { identifier in
            PaletteCommand(id: identifier, title: identifier, systemImage: "circle") {}
        }
        let fromANote = CommandPalette(commands: commands, recentCommandIdentifiers: .constant([]), context: .document) {}
        XCTAssertEqual(fromANote.items.prefix(3).map(\.id), ["find-in-note", "export-pdf", "rename"])
        let fromTheList = CommandPalette(commands: commands, recentCommandIdentifiers: .constant([]), context: .fileList) {}
        XCTAssertEqual(fromTheList.items.prefix(3).map(\.id), ["filter-files", "collapse-folders", "new-folder"])
    }
}
