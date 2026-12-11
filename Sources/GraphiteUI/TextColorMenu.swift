/**
 * File: TextColorMenu.swift
 * -------------------------
 * Layer: UI
 * Description: The iPhone's menu of text colours, shared by the Aa panel's colour dot and the edit menu's Format › Color:
 *              Settings › Colors's colours, Other Color… for any colour once through the system colour picker
 *              (`OtherColorPicker`), Add to Favorites for a colour the text has that the list has not, and Remove Color.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

#if canImport(UIKit)
import GraphiteCore
import SwiftUI
import UIKit

/// The text colours a menu offers. A colour is kept in the note as its hex alone (`~={#3a7bd5}text=~`), so any colour can
/// colour text once, and one worth keeping joins the favorite colors of Settings › Colors, which the Pencil bar shows too
/// (asked 2026-12-03 from an iPhone, with the Aa panel's eight colours: "add new colors to our fav list … or just color a
/// new random color once"). A long list scrolls in the menu, as the system's menus do.
@MainActor
enum TextColorMenu {
    /// What the menu's items do.
    struct Actions {
        /// Colours the selection or the word at the cursor in the hex.
        let apply: (_ hex: String) -> Void
        /// Takes the colour away.
        let remove: () -> Void
        /// Opens the system colour picker, starting at the hex.
        let pickOtherColor: (_ startingHex: String?) -> Void
        /// Adds the hex to Settings › Colors's favorite colors; nil where they cannot be changed from here.
        let addToFavorites: ((_ hex: String) -> Void)?
    }

    /// The colours, the one `checkedHex` names ticked; then Other Color… and, while the text's colour (`appliedHex`) is
    /// none of the colours, Add to Favorites with that colour's swatch; then Remove Color, faded while the text has none.
    static func elements(colors: [PaletteColor], checkedHex: String?, appliedHex: String?, actions: Actions) -> [UIMenuElement] {
        let colorActions: [UIMenuElement] = colors.map { color in
            UIAction(title: color.displayName, image: swatch(hex: color.hex), state: sameColor(color.hex, checkedHex) ? .on : .off) { _ in
                actions.apply(color.hex)
            }
        }
        var choices: [UIMenuElement] = [
            UIAction(title: "Other Color…", image: UIImage(systemName: "paintpalette")) { _ in actions.pickOtherColor(appliedHex ?? checkedHex) },
        ]
        if let appliedHex, let addToFavorites = actions.addToFavorites, FavoriteColorEditing.offersKeeping(hex: appliedHex, in: colors) {
            choices.append(UIAction(title: "Add to Favorites", image: swatch(hex: appliedHex)) { _ in addToFavorites(appliedHex) })
        }
        let remove = UIAction(title: "Remove Color", image: UIImage(systemName: "xmark.circle"), attributes: appliedHex == nil ? .disabled : []) { _ in
            actions.remove()
        }
        return colorActions + [UIMenu(options: .displayInline, children: choices), UIMenu(options: .displayInline, children: [remove])]
    }

    /// Whether two hexes are one colour, however they are written.
    static func sameColor(_ hex: String, _ otherHex: String?) -> Bool {
        guard let otherHex, let canonical = TextColorMarkup.canonicalHex(hex) else { return false }
        return canonical == TextColorMarkup.canonicalHex(otherHex)
    }

    static func swatch(hex: String) -> UIImage? { ColorSwatch.uiImage(hex: hex) }
}
#endif
