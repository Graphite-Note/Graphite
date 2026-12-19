/**
 * File: PhoneEditMenuFormat.swift
 * -------------------------------
 * Layer: UI
 * Description: The iPhone's edit menu over selected text: Format right after Cut, Copy and Paste, with the marks
 *              already applied checked and the text's colour among them, as Notes and Bear offer them, instead of buttons
 *              appearing in the keyboard bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 03/12/2026
 */

#if canImport(UIKit)
import UIKit

/// Formats a selection from the system's edit menu on an iPhone, so the keyboard bar's buttons never
/// make room for selection tools.
@MainActor
enum PhoneEditMenuFormat {
    /// The marks Format offers, in the Aa panel's words and symbols.
    static let marks: [KeyboardBarMark] = [.bold, .italic, .strikethrough, .highlight, .code, .inlineMath]

    /// The menu's elements: the system's own up to and with Cut, Copy and Paste, then Format, then the
    /// rest of the system's and Graphite's, without a second Format or Color.
    /// - Parameter textColor: Format's Color menu; nil while Colors is off, when Format has no Color.
    static func arranged(suggestedActions: [UIMenuElement], extraItems: [UIMenuElement], state: KeyboardBarSelectionState,
                         textColor: UIMenu? = nil, run: @escaping @MainActor (EditorCommand) -> Void) -> [UIMenuElement] {
        let format = formatMenu(state: state, textColor: textColor, run: run)
        let standardEditIndex = suggestedActions.firstIndex { element in (element as? UIMenu)?.identifier == .standardEdit }
        let insertionIndex = standardEditIndex.map { index in index + 1 } ?? 0
        var elements = suggestedActions
        elements.insert(format, at: insertionIndex)
        return elements + extraItems.compactMap(removingFormatMenu)
    }

    /// Format: the marks, Highlight Color after Highlight and then Color while Colors is on (reported 2026-12-03 from an
    /// iPhone: the colour was in the Aa panel and in a Color submenu at the far end of the edit menu, never in Format with
    /// the other marks), then Link to Note and Comment.
    static func formatMenu(state: KeyboardBarSelectionState, textColor: UIMenu? = nil,
                           run: @escaping @MainActor (EditorCommand) -> Void) -> UIMenu {
        var markActions: [UIMenuElement] = marks.map { mark in
            UIAction(title: mark.title, image: UIImage(systemName: mark.systemImage), state: state.marks.contains(mark) ? .on : .off) { _ in
                run(mark.command)
            }
        }
        if let highlightIndex = marks.firstIndex(of: .highlight) {
            markActions.insert(contentsOf: [HighlightColorMenu.menu(state: state, run: run)] + (textColor.map { textColor in [textColor] } ?? []),
                               at: highlightIndex + 1)
        }
        let link = UIAction(title: "Link to Note", image: UIImage(systemName: "link")) { _ in run(.insertWikilink) }
        let comment = UIAction(title: "Comment", image: UIImage(systemName: "eye.slash")) { _ in run(.comment) }
        let insertions = UIMenu(options: .displayInline, children: [link, comment])
        return UIMenu(title: "Format", image: UIImage(systemName: "textformat"), children: markActions + [insertions])
    }

    /// Format's Color: the text colour menu (`TextColorMenu`), the selection's colour ticked; nil without colours.
    static func colorMenu(colors: [PaletteColor], appliedHex: String?, actions: TextColorMenu.Actions) -> UIMenu? {
        guard !colors.isEmpty else { return nil }
        return UIMenu(title: "Color", image: UIImage(systemName: "paintpalette"),
                      children: TextColorMenu.elements(colors: colors, checkedHex: appliedHex, appliedHex: appliedHex, actions: actions))
    }

    /// The element without Graphite's later Format, Color and Highlight Color submenus, which the menu above replaces.
    private static func removingFormatMenu(_ element: UIMenuElement) -> UIMenuElement? {
        guard let menu = element as? UIMenu else { return element }
        if menu.title == "Format" || menu.title == "Color" || menu.title == HighlightColorMenu.title { return nil }
        guard menu.options.contains(.displayInline) else { return menu }
        return menu.replacingChildren(menu.children.compactMap(removingFormatMenu))
    }
}
#endif
