/**
 * File: PhoneEditMenuFormat.swift
 * -------------------------------
 * Layer: UI
 * Description: The iPhone's edit menu over selected text: Format right after Cut, Copy and Paste, with the marks
 *              already applied checked, as Notes and Bear offer them, instead of buttons appearing in the keyboard bar.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import UIKit

/// Formats a selection from the system's edit menu on an iPhone, so the keyboard bar's buttons never
/// make room for selection tools.
@MainActor
enum PhoneEditMenuFormat {
    /// The marks Format offers, in the keyboard bar's words and symbols.
    static let items: [KeyboardBarItem] = [.bold, .italic, .strikethrough, .highlight, .code, .inlineMath]

    /// The menu's elements: the system's own up to and with Cut, Copy and Paste, then Format, then the
    /// rest of the system's and Graphite's, without a second Format.
    static func arranged(suggestedActions: [UIMenuElement], extraItems: [UIMenuElement], state: KeyboardBarSelectionState,
                         run: @escaping @MainActor (EditorCommand) -> Void) -> [UIMenuElement] {
        let format = formatMenu(state: state, run: run)
        let standardEditIndex = suggestedActions.firstIndex { element in (element as? UIMenu)?.identifier == .standardEdit }
        let insertionIndex = standardEditIndex.map { index in index + 1 } ?? 0
        var elements = suggestedActions
        elements.insert(format, at: insertionIndex)
        return elements + extraItems.compactMap(removingFormatMenu)
    }

    static func formatMenu(state: KeyboardBarSelectionState, run: @escaping @MainActor (EditorCommand) -> Void) -> UIMenu {
        let marks: [UIMenuElement] = items.compactMap { item in
            item.command.map { command in
                UIAction(title: item.title, image: UIImage(systemName: item.systemImage), state: state.appliedItems.contains(item) ? .on : .off) { _ in
                    run(command)
                }
            }
        }
        let link = UIAction(title: "Link to Note", image: UIImage(systemName: "link")) { _ in run(.insertWikilink) }
        let comment = UIAction(title: "Comment", image: UIImage(systemName: "eye.slash")) { _ in run(.comment) }
        return UIMenu(title: "Format", image: UIImage(systemName: "textformat"), children: marks + [UIMenu(options: .displayInline, children: [link, comment])])
    }

    /// The element without Graphite's later Format submenu, which the menu above replaces.
    private static func removingFormatMenu(_ element: UIMenuElement) -> UIMenuElement? {
        guard let menu = element as? UIMenu else { return element }
        if menu.title == "Format" { return nil }
        guard menu.options.contains(.displayInline) else { return menu }
        return menu.replacingChildren(menu.children.compactMap(removingFormatMenu))
    }
}
#endif
