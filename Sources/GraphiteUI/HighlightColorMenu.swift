/**
 * File: HighlightColorMenu.swift
 * ------------------------------
 * Layer: UI
 * Description: The menu of highlight colours of the iPhone's Aa panel, its edit menu's Format and the iPad's keyboard
 *              row: the theme's own colour (Default), the six colours of `HighlightColor` and Remove Highlight.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// The highlight colours as a touch screen's menus list them, each with its dot, as `TextColorMenu` lists the text's.
@MainActor
enum HighlightColorMenu {
    static let title = EditorContextMenuContent.highlightColorTitle

    /// Default and the six colours, the one `checked` names ticked (`.some(nil)` ticks Default, nil ticks none); then
    /// Remove Highlight when `remove` is given, faded outside a highlight (`isInHighlight`).
    static func elements(checked: HighlightColor??, isInHighlight: Bool, apply: @escaping (HighlightColor?) -> Void,
                         remove: (() -> Void)?) -> [UIMenuElement] {
        let defaultColor = UIAction(title: "Default", image: UIImage(systemName: "highlighter"), state: checked == .some(nil) ? .on : .off) { _ in apply(nil) }
        let colors: [UIMenuElement] = HighlightColor.allCases.map { color in
            UIAction(title: color.title, image: color.swatchImage, state: checked == .some(color) ? .on : .off) { _ in apply(color) }
        }
        guard let remove else { return [defaultColor] + colors }
        let removal = UIAction(title: "Remove Highlight", image: UIImage(systemName: "xmark.circle"), attributes: isInHighlight ? [] : .disabled) { _ in
            remove()
        }
        return [defaultColor] + colors + [UIMenu(options: .displayInline, children: [removal])]
    }

    /// The edit menu's Highlight Color, under Format: the selection's colour ticked, and Remove Highlight.
    static func menu(state: KeyboardBarSelectionState, run: @escaping @MainActor (EditorCommand) -> Void) -> UIMenu {
        let isInHighlight = state.marks.contains(.highlight)
        return UIMenu(title: title, image: UIImage(systemName: "highlighter"),
                      children: elements(checked: isInHighlight ? .some(state.highlightColor) : nil, isInHighlight: isInHighlight,
                                         apply: { color in run(.highlightColor(color)) }, remove: { run(.highlight) }))
    }
}
#endif
