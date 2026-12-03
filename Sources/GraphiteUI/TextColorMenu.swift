/**
 * File: TextColorMenu.swift
 * -------------------------
 * Layer: UI
 * Description: The iPhone's menu of text colours, shared by the Aa panel's colour dot and the edit menu's Format › Color:
 *              Settings › Colors's colours, Other Color… for any colour once through the system colour picker, Add to
 *              Favorites for a colour the text has that the list has not, and Remove Color.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 03/12/2026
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
        if let appliedHex, let addToFavorites = actions.addToFavorites, offersAddingToFavorites(appliedHex, colors: colors) {
            choices.append(UIAction(title: "Add to Favorites", image: swatch(hex: appliedHex)) { _ in addToFavorites(appliedHex) })
        }
        let remove = UIAction(title: "Remove Color", image: UIImage(systemName: "xmark.circle"), attributes: appliedHex == nil ? .disabled : []) { _ in
            actions.remove()
        }
        return colorActions + [UIMenu(options: .displayInline, children: choices), UIMenu(options: .displayInline, children: [remove])]
    }

    /// Whether Add to Favorites is offered for the text's colour: a colour, and none of the list's.
    static func offersAddingToFavorites(_ hex: String, colors: [PaletteColor]) -> Bool {
        TextColorMarkup.canonicalHex(hex) != nil && !FavoriteColorEditing.contains(hex: hex, in: colors)
    }

    /// Whether two hexes are one colour, however they are written.
    static func sameColor(_ hex: String, _ otherHex: String?) -> Bool {
        guard let otherHex, let canonical = TextColorMarkup.canonicalHex(hex) else { return false }
        return canonical == TextColorMarkup.canonicalHex(otherHex)
    }

    static func swatch(hex: String) -> UIImage? { ColorSwatch.uiImage(hex: hex) }
}

/// The system colour picker for a text colour, as a sheet over the note at full height (at half height its last row was cut
/// off on an iPhone 17 Pro). It hands back one colour, the last one picked, when it closes, so the text is coloured once,
/// as one step that can be undone; closed with no colour picked, nothing. The note that had the keyboard gets it back: the
/// sheet took it, and nothing gave it back.
@MainActor
final class TextColorPicker: NSObject, UIColorPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private var choose: ((String) -> Void)?
    /// The picker holds its delegate weakly, so one picker's delegate keeps itself until the picker closes; no process-wide
    /// object holds it (FR-48).
    private var keptWhilePresented: TextColorPicker?
    private var pickedHex: String?
    /// The view that had the keyboard when the picker opened, given it back when the picker closes.
    private weak var keyboardOwner: UIResponder?

    /// Presents the picker from `view`'s window, starting at `startingHex`, and calls `choose` once with the hex picked.
    static func present(from view: UIView, startingHex: String?, choose: @escaping (String) -> Void) {
        TextColorPicker().present(from: view, startingHex: startingHex, choose: choose)
    }

    private func present(from view: UIView, startingHex: String?, choose: @escaping (String) -> Void) {
        guard var presenter = view.window?.rootViewController else { return }
        while let presented = presenter.presentedViewController { presenter = presented }
        let picker = UIColorPickerViewController()
        picker.title = "Text Color"
        picker.supportsAlpha = false
        if let startingHex, let color = UIColor(graphiteHex: startingHex) { picker.selectedColor = color }
        picker.delegate = self
        picker.presentationController?.delegate = self
        self.choose = choose
        pickedHex = nil
        keyboardOwner = view.isFirstResponder ? view : view.window.flatMap(Self.firstResponder(in:))
        keptWhilePresented = self
        presenter.present(picker, animated: true)
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        pickedHex = Color(uiColor: color).sRGBHex
    }

    /// The picker's close button.
    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        finish()
    }

    /// The sheet swiped down or a tap outside it.
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish()
    }

    private func finish() {
        let chosenHex = pickedHex
        let chooseColor = choose
        let owner = keyboardOwner
        pickedHex = nil
        choose = nil
        keyboardOwner = nil
        keptWhilePresented = nil
        if let chosenHex, let chooseColor { chooseColor(chosenHex) }
        owner?.becomeFirstResponder()
    }

    /// The view with the keyboard in `view`'s hierarchy, if any.
    private static func firstResponder(in view: UIView) -> UIResponder? {
        if view.isFirstResponder { return view }
        for subview in view.subviews { if let responder = firstResponder(in: subview) { return responder } }
        return nil
    }
}
#endif
