/**
 * File: FullColourChoiceTests.swift
 * ---------------------------------
 * Layer: Tests
 * Description: Any colour wherever a colour is chosen (Docs/Full-colour-choice-todo.md): the notes' Color menus end with
 *              Other Color… and offer Add to Favorites for a colour the text has, the canvas offers the favorite colours
 *              and a colour of its own, colours picked for PDF markup are kept with the favorite colours, and the
 *              notebook's cover and paper, a property choice and the presentation's ink take any colour.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
import SwiftUI
import GraphiteCore
import GraphiteApple
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif
@testable import GraphiteUI

@MainActor
final class FullColourChoiceTests: XCTestCase {
    // MARK: Note text colour

    private func menuActions(text: String = "", selection: NSRange = NSRange(), pickOtherColor: (() -> Void)?,
                             addToFavorites: ((String) -> Void)? = nil) -> EditorContextMenuActions {
        EditorContextMenuActions(run: { _ in }, noteState: { (text as NSString, selection) }, apply: { _ in }, insertBlock: { _ in },
                                 colors: PaletteColor.defaultPalette, insertColor: { _, _ in }, linkToNote: {}, template: nil,
                                 pickOtherColor: pickOtherColor, addToFavorites: addToFavorites)
    }

    /// The entries of the submenu of this name, through groups, flattened; empty when there is none.
    private func submenuEntries(named name: String, in entries: [EditorContextMenuEntry]) -> [EditorContextMenuEntry] {
        for entry in entries {
            switch entry.content {
            case .submenu(let children) where entry.title == name: return flattened(children)
            case .group(let children), .submenu(let children):
                let found = submenuEntries(named: name, in: children)
                if !found.isEmpty { return found }
            case .action: continue
            }
        }
        return []
    }

    private func flattened(_ entries: [EditorContextMenuEntry]) -> [EditorContextMenuEntry] {
        entries.flatMap { entry -> [EditorContextMenuEntry] in
            if case .group(let children) = entry.content { return flattened(children) }
            return [entry]
        }
    }

    private func perform(_ entry: EditorContextMenuEntry?) {
        guard case .action(_, let perform)? = entry?.content else { return XCTFail("Not an action.") }
        perform()
    }

    func testTheFormatMenusColorEndsWithOtherColorWhichOpensThePicker() throws {
        var pickerOpenings = 0
        let color = submenuEntries(named: "Color", in: EditorContextMenuContent.formatMenuEntries(actions: menuActions(pickOtherColor: { pickerOpenings += 1 })))
        XCTAssertEqual(Array(color.map(\.title).prefix(PaletteColor.defaultPalette.count)), PaletteColor.defaultPalette.map(\.displayName))
        XCTAssertEqual(color.last?.title, "Other Color…")
        perform(color.last)
        XCTAssertEqual(pickerOpenings, 1)

        let withoutPicker = submenuEntries(named: "Color", in: EditorContextMenuContent.formatMenuEntries(actions: menuActions(pickOtherColor: nil)))
        XCTAssertFalse(withoutPicker.contains { entry in entry.title == "Other Color…" }, "No item where no picker can open.")
    }

    func testTheContextMenuOffersAddToFavoritesForATextColourTheListHasNot() throws {
        let text = "Plain ~={#1a7f6b}teal words=~ end"
        let insideTeal = NSRange(location: (text as NSString).range(of: "teal").location, length: 4)
        var kept: [String] = []
        let actions = menuActions(text: text, selection: insideTeal, pickOtherColor: {}, addToFavorites: { hex in kept.append(hex) })
        let color = submenuEntries(named: "Color", in: EditorContextMenuContent.entries(actions: actions, editorActions: EditorActions()))
        let titles = color.map(\.title)
        XCTAssertEqual(Array(titles.suffix(3)), ["Other Color…", "Add to Favorites", "Remove"])
        let addition = color.first { entry in entry.title == "Add to Favorites" }
        XCTAssertEqual(addition?.swatchHex, "#1a7f6b", "Drawn with the colour it keeps.")
        perform(addition)
        XCTAssertEqual(kept, ["#1a7f6b"])

        let red = "~={#e93147}red=~"
        let insideRed = NSRange(location: 11, length: 1)
        let inList = submenuEntries(named: "Color", in: EditorContextMenuContent.entries(
            actions: menuActions(text: red, selection: insideRed, pickOtherColor: {}, addToFavorites: { _ in }), editorActions: EditorActions()))
        XCTAssertFalse(inList.contains { entry in entry.title == "Add to Favorites" }, "A colour of the list is kept already.")
    }

    // MARK: Canvas

    func testTheCanvasOffersTheFavoriteColorsOnceAndTheSelectionsOwnColour() throws {
        let favorites = [PaletteColor(name: "red", hex: "#e93147"), PaletteColor(name: "blue", hex: "#086ddd"), PaletteColor(name: "again", hex: "#086DDD"),
                         PaletteColor(name: "pink", hex: "#d53984")]
        let own = try XCTUnwrap(CanvasColor(text: "#1a7f6b"))
        let offered = CanvasKeptColors.offered(favorites: favorites, current: own)
        XCTAssertEqual(offered.map(\.name), ["Blue", "Pink", own.name], "Red is the format's first colour, shown with the six.")
        XCTAssertEqual(offered.map(\.color.text), ["#086ddd", "#d53984", "#1a7f6b"])
        XCTAssertEqual(CanvasKeptColors.offered(favorites: favorites, current: .preset(2)).count, 2, "A preset stands in the presets' row.")
        XCTAssertEqual(CanvasKeptColors.offered(favorites: favorites, current: CanvasColor(text: "#086DDD")).count, 2, "A favorite is not shown twice.")
    }

    // MARK: PDF markup

    func testAColourChosenForPDFMarkupIsKeptWithTheFavoriteColorsOnce() throws {
        let teal = PDFTextColor(red: 0x1a / 255.0, green: 0x7f / 255.0, blue: 0x6b / 255.0)
        let kept = try XCTUnwrap(PDFMarkupRowColors.keeping(teal, inStoredPalette: nil))
        let favorites = GraphitePreferences.colorPalette(decoding: kept)
        XCTAssertEqual(favorites.map(\.hex), PaletteColor.defaultPalette.map(\.hex) + ["#1a7f6b"])
        XCTAssertEqual(PDFMarkupRowColors.keeping(teal, inStoredPalette: kept), kept, "Kept once.")
        XCTAssertNil(PDFMarkupRowColors.keeping(.black, inStoredPalette: nil), "Black stands before the favorites already.")
        XCTAssertEqual(PDFMarkupRowColors.choices(storedPalette: kept).last?.color.hex, "#1a7f6b", "The row lists it.")
    }

    /// Settings › Colors lets two favourites have one name, and one be called black. The row told its swatches apart by name,
    /// so the second showed the first one's colour, and drew in it.
    func testFavoriteColoursOfOneNameAreEachOfferedForPDFMarkup() throws {
        let palette = [PaletteColor(name: "black", hex: "#333333"), PaletteColor(name: "red", hex: "#e93147"), PaletteColor(name: "Red", hex: "#aa0000"),
                       PaletteColor(name: "red", hex: "#e93147"), PaletteColor(name: "", hex: "#1a7f6b")]
        let choices = PDFMarkupRowColors.choices(storedPalette: try JSONEncoder().encode(palette))
        XCTAssertEqual(choices.map(\.color.hex), ["#000000", "#333333", "#e93147", "#aa0000", "#1a7f6b"])
        XCTAssertEqual(choices.map(\.name), ["Black", "Black (#333333)", "Red", "Red (#AA0000)", "Teal"])
        XCTAssertEqual(Set(PDFMarkupTextFormatMenus.colors(storedPalette: try JSONEncoder().encode(palette), current: .black).map(\.id)).count, 5)
    }

    // MARK: Notebook

    func testANotebooksCoverRowShowsAPickedColourAfterTheOfferedOnes() throws {
        let picked = try XCTUnwrap(NotebookCoverColor(hex: "#1a7f6b"))
        XCTAssertEqual(NotebookCoverSettings.shownColors(chosen: picked), NotebookCoverColor.presets + [picked])
        XCTAssertEqual(NotebookCoverSettings.shownColors(chosen: .green), NotebookCoverColor.presets)
    }

    func testANotebooksPaperTakesAnyColourAndNamesTheOfferedOnes() {
        XCTAssertEqual(DrawingBackground.notebookPaperColor(hex: nil), .white)
        XCTAssertEqual(DrawingBackground.notebookPaperColor(hex: DrawingBackground.ivory.colorHex?.uppercased()), .ivory)
        XCTAssertNil(DrawingBackground.notebookPaperColor(hex: "#e6f2ff"), "A colour picked is none of the offered ones.")
        XCTAssertEqual(DrawingBackground.notebookPaperColorTitle(hex: "#e6f2ff"), "Custom")
        XCTAssertNil(DrawingBackground.storedNotebookPaperHex(of: .white), "White is the default, written as nothing.")
        XCTAssertEqual(DrawingBackground.storedNotebookPaperHex(of: .yellow), DrawingBackground.yellow.colorHex)
    }

    // MARK: Property choices

    func testAPropertyChoicesColourRowShowsAPickedColourAfterNotionsNine() {
        let picked = PropertyChoiceColor(name: "#1a7f6b")
        XCTAssertEqual(PropertyChoicePicker.shownColors(chosen: picked), PropertyChoiceColor.offered + [picked])
        XCTAssertEqual(PropertyChoicePicker.shownColors(chosen: .blue), PropertyChoiceColor.offered)
        XCTAssertEqual(picked.title, "Color #1a7f6b")
    }

    // MARK: Colours picked one after another

    /// The Mac's colour panel stays open and hands back each colour picked to what it was opened for. The choices as they
    /// were then were written each time, which took back what had been changed in the others since.
    func testAColourPickedLaterKeepsWhatHappenedToTheOtherChoicesMeanwhile() async throws {
        let store = VaultStore(root: try TemporaryVault.make(prefix: "Choices", for: self).root)
        let book = PropertyChoiceBook()
        try await book.save(.starting(style: .select, withValues: ["fiction", "poetry"]), forKey: "genre", in: store)
        func pickForFiction(_ hex: String) async throws {
            try await book.change(choicesForKey: "Genre", in: store) { choices in choices.recoloring("fiction", to: PropertyChoiceColor(name: hex)) }
        }
        try await pickForFiction("#1a7f6b")
        try await book.change(choicesForKey: "genre", in: store) { choices in choices.recoloring("poetry", to: .red).adding("essay") }
        try await pickForFiction("#aa3355")
        let choices = try XCTUnwrap(book.choices(forKey: "genre", in: store)).choices
        XCTAssertEqual(choices.map(\.value), ["fiction", "poetry", "essay"])
        XCTAssertEqual(choices.map(\.color).prefix(2), [.custom(hex: "#aa3355"), .red])

        // Neither a choice removed since nor a property that is text again comes back.
        try await book.change(choicesForKey: "genre", in: store) { choices in choices.removing("fiction") }
        try await pickForFiction("#123456")
        XCTAssertEqual(book.choices(forKey: "genre", in: store)?.choices.map(\.value), ["poetry", "essay"])
        try await book.save(nil, forKey: "genre", in: store)
        try await pickForFiction("#123456")
        XCTAssertNil(book.choices(forKey: "genre", in: store))
    }

    func testEveryColourPickedForACanvasIsKeptAmongTheFavourites() throws {
        var storedPalette = Optional(try JSONEncoder().encode([PaletteColor(name: "red", hex: "#e93147")]))
        let binding = Binding(get: { storedPalette }, set: { palette in storedPalette = palette })
        for hex in ["#1a7f6b", "#aa3355"] { CanvasColorChooser.keep(hex: hex, in: binding) }
        XCTAssertEqual(GraphitePreferences.colorPalette(decoding: storedPalette).map { color in color.hex.lowercased() }, ["#e93147", "#1a7f6b", "#aa3355"])
    }
}
