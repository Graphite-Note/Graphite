/**
 * File: PencilNewColorPicking.swift
 * ---------------------------------
 * Layer: UI
 * Description: Picking a new color at the Pencil bar and keeping it as a swatch, held by the bar's row so that it goes on
 *              while the row changes form around the new swatch.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 28/12/2026
 */

import SwiftUI
import GraphiteCore

#if canImport(UIKit)
/// The two lists of colors the bar shows, where Settings › Colors keeps them, which `GraphitePreferences` follows.
struct PencilBarPalettes {
    /// Which list: the favorite colors for writing, or the highlighter's own while a highlighter is in use.
    enum List {
        case favorites, highlighter
    }

    let storedFavorites: Binding<Data?>
    let storedHighlighterColors: Binding<Data?>

    func colors(in list: List) -> [PaletteColor] {
        switch list {
        case .favorites: GraphitePreferences.colorPalette(decoding: storedFavorites.wrappedValue)
        case .highlighter: GraphitePreferences.highlighterPalette(decoding: storedHighlighterColors.wrappedValue)
        }
    }

    func store(_ colors: [PaletteColor], in list: List) {
        guard let encodedColors = try? JSONEncoder().encode(colors) else { return } // A list of names and hexes always encodes.
        switch list {
        case .favorites: storedFavorites.wrappedValue = encodedColors
        case .highlighter: storedHighlighterColors.wrappedValue = encodedColors
        }
    }
}

/// The color picker that the plus and Other Color open. The ink draws in each color picked, and the color is kept as a
/// swatch at the end of the strip: at once where the picker says it was picked, and otherwise when the picker closes.
/// Colors picked one after another in one opening change that one swatch, so a search leaves one new color and not ten.
@MainActor @Observable
final class PencilNewColorPicking {
    @ObservationIgnored let plusPicker = PencilColorPickerPresenter()
    @ObservationIgnored let otherColorPicker = PencilColorPickerPresenter()
    /// How many swatches were added while the bar is shown: each one scrolls the strip to its end, where the
    /// new color stands, so a color saved past the strip's edge comes into view (the request of 2026-11-17 that
    /// a color picked from the plus be added "immediately").
    private(set) var savedAdditionCount = 0

    /// How many colors the strip holds with the new one that it has yet to scroll to; nil once it has.
    @ObservationIgnored private(set) var awaitedSwatchCount: Int?

    func colorWasAdded(swatchCount: Int) {
        savedAdditionCount += 1
        awaitedSwatchCount = swatchCount
    }

    func newSwatchWasRevealed() { awaitedSwatchCount = nil }

    /// Opens `picker` for a new color of `list`, pointing at `sourceRect` of its control.
    func pick(with picker: PencilColorPickerPresenter, sourceRect: CGRect, title: String, toolbox: PencilToolbox, palettes: PencilBarPalettes,
              list: PencilBarPalettes.List, fixedLeadingHex: String?) {
        var addedColorIdentifier: PaletteColor.ID?
        picker.present(hex: toolbox.presetInUse.colorHex, title: title, sourceRect: sourceRect) { [weak self] pickedHex, phase in
            toolbox.chooseColor(hex: pickedHex)
            // Black stands before the strip already.
            let isFixedLeadingColor = TextColorMarkup.canonicalHex(pickedHex) == fixedLeadingHex.flatMap(TextColorMarkup.canonicalHex)
            guard phase != .moving, !isFixedLeadingColor else { return }
            let colorsBefore = palettes.colors(in: list)
            let saved = FavoriteColorEditing.savingPickedColor(hex: pickedHex, addedColorIdentifier: addedColorIdentifier, in: colorsBefore)
            let isNewSwatch = addedColorIdentifier == nil && saved.addedColorIdentifier != nil
            addedColorIdentifier = saved.addedColorIdentifier
            guard saved.palette != colorsBefore else { return }
            if isNewSwatch {
                self?.colorWasAdded(swatchCount: saved.palette.count)
                palettes.store(saved.palette, in: list) // Not animated, for the strip to scroll to it (`PencilColorStrip.revealNewSwatch`).
            } else {
                withAnimation(GraphiteMotion.animation(for: .control)) { palettes.store(saved.palette, in: list) }
            }
        }
    }
}
#endif
