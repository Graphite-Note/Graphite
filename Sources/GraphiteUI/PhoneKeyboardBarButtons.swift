/**
 * File: PhoneKeyboardBarButtons.swift
 * -----------------------------------
 * Layer: UI
 * Description: The buttons of the iPhone's keyboard bar: drawn in the label colour, marked when their mark or block
 *              applies at the selection, the Heading button that names the level, and the context button's menus
 *              for a list, a table and a link.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */

#if canImport(UIKit)
import SwiftUI
import UIKit
import GraphiteCore

extension PhoneKeyboardBar {
    /// A 44-point button in the label colour; selected, it sits on a soft fill, as the keyboard's own
    /// format controls show an applied mark.
    func makeButton(title: String, systemImage: String?) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        if let systemImage {
            configuration.image = UIImage(systemName: systemImage, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular))
        }
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .zero
        configuration.background.cornerRadius = 12
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = title
        button.toolTip = title
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 44), button.heightAnchor.constraint(equalToConstant: 44)])
        return button
    }

    func makeItemButton(_ item: KeyboardBarItem) -> UIButton {
        guard item != .heading else { return makeHeadingButton() }
        let button = makeButton(title: item.title, systemImage: item.systemImage)
        button.addAction(UIAction { [weak self] _ in self?.tapped(item) }, for: .touchUpInside)
        if item == .undo { offerRedo(onLongPressOf: button) }
        return button
    }

    /// Undo stays one tap; held, it shows a menu with Redo, as Safari's Back button shows its history.
    private func offerRedo(onLongPressOf button: UIButton) {
        button.showsMenuAsPrimaryAction = false
        button.accessibilityHint = "Hold for Redo."
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            guard let self else { return completion([]) }
            completion([self.redoAction()])
        }])
    }

    func redoAction() -> UIAction {
        UIAction(title: KeyboardBarItem.redo.title, image: UIImage(systemName: KeyboardBarItem.redo.systemImage),
                 attributes: canRedo() ? [] : .disabled) { [weak self] _ in self?.perform(.redo, changesText: true) }
    }

    private func tapped(_ item: KeyboardBarItem) {
        if item == .template {
            feedback.click()
            actions.insertTemplate?()
            return
        }
        guard let command = item.command else { return }
        perform(command, changesText: item.changesText)
    }

    /// Says what it does: "H" with a small chevron for body text, the level (H2) on a heading, whose
    /// menu lists Body and the six levels with the current one checked.
    private func makeHeadingButton() -> UIButton {
        let button = makeButton(title: KeyboardBarItem.heading.title, systemImage: nil)
        button.accessibilityHint = "Makes the line a heading or body text."
        button.showsMenuAsPrimaryAction = true
        button.preferredMenuElementOrder = .fixed
        button.menu = UIMenu(title: "Heading", children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.headingMenuItems() ?? [])
        }])
        return button
    }

    private func headingMenuItems() -> [UIMenuElement] {
        let current = state.headingLevel ?? 0
        let body = UIAction(title: "Body", state: current == 0 ? .on : .off) { [weak self] _ in
            guard let level = self?.state.headingLevel else { return }
            // Choosing the line's own level again takes the heading away.
            self?.perform(.heading(level), changesText: true)
        }
        let levels = (1...6).map { level in
            UIAction(title: "Heading \(level)", state: current == level ? .on : .off) { [weak self] _ in
                guard current != level else { return }
                self?.perform(.heading(level), changesText: true)
            }
        }
        return [body, UIMenu(options: .displayInline, children: levels)]
    }

    /// The Heading button's words: "H" with a chevron for body text, "H1" to "H6" on a heading.
    static func headingTitle(for level: Int?) -> AttributedString {
        var title = AttributedString(level.map { level in "H\(level)" } ?? "H")
        title.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        return title
    }

    static func makeSeparator() -> UIView {
        let separator = UIView()
        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([separator.widthAnchor.constraint(equalToConstant: 1), separator.heightAnchor.constraint(equalToConstant: 22)])
        let holder = UIView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(separator)
        NSLayoutConstraint.activate([
            holder.widthAnchor.constraint(equalToConstant: 9), holder.heightAnchor.constraint(equalToConstant: 22),
            separator.centerXAnchor.constraint(equalTo: holder.centerXAnchor), separator.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
        ])
        return holder
    }

    // MARK: State

    /// Marks the buttons whose mark or block applies, names the heading level and shows the context
    /// button for a list, a table or a link; no chosen button moves.
    func showState(_ newState: KeyboardBarSelectionState) {
        state = newState
        for (item, button) in itemButtons where item != .heading {
            Self.mark(button, isApplied: newState.appliedItems.contains(item))
        }
        if let headingButton = itemButtons[.heading] {
            Self.mark(headingButton, isApplied: newState.headingLevel != nil)
            headingButton.configuration?.attributedTitle = Self.headingTitle(for: newState.headingLevel)
            headingButton.configuration?.image = newState.headingLevel == nil
                ? UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .bold)) : nil
            headingButton.configuration?.imagePlacement = .trailing
            headingButton.configuration?.imagePadding = 2
            headingButton.accessibilityValue = newState.headingLevel.map { level in "Heading \(level)" } ?? "Body"
        }
        showContext(newState.context)
    }

    /// An applied mark: selected for VoiceOver, on a soft fill to see.
    private static func mark(_ button: UIButton, isApplied: Bool) {
        button.isSelected = isApplied
        button.configuration?.background.backgroundColor = isApplied ? .tertiarySystemFill : .clear
    }

    /// The context button's place stays in the bar while no context shows: it only fades, so nothing beside it moves.
    private func showContext(_ context: KeyboardBarContext?) {
        let wasShown = contextButton.isEnabled
        if let context {
            let presentation = Self.contextPresentation(context)
            contextButton.configuration?.image = UIImage(systemName: presentation.systemImage,
                                                         withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular))
            contextButton.accessibilityLabel = presentation.title
            contextButton.menu = contextMenu(for: context)
        }
        guard wasShown != (context != nil) else { return }
        contextButton.isEnabled = context != nil
        contextButton.isAccessibilityElement = context != nil
        let change = { [contextButton] in contextButton.alpha = context == nil ? 0 : 1 }
        if let animation = GraphiteMotion.animation(for: .control), window != nil { UIView.animate(animation, changes: change) } else { change() }
    }

    func configureContextButton() {
        var configuration = UIButton.Configuration.plain()
        configuration.baseForegroundColor = .tintColor
        configuration.contentInsets = .zero
        contextButton.configuration = configuration
        contextButton.showsMenuAsPrimaryAction = true
        contextButton.preferredMenuElementOrder = .fixed
        contextButton.isEnabled = false
        contextButton.isAccessibilityElement = false
        contextButton.alpha = 0
        contextButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([contextButton.widthAnchor.constraint(equalToConstant: 44), contextButton.heightAnchor.constraint(equalToConstant: 44)])
    }

    static func contextPresentation(_ context: KeyboardBarContext) -> (title: String, systemImage: String) {
        switch context {
        case .list: ("List Options", "list.bullet.indent")
        case .table: ("Table Options", "tablecells")
        case .link: ("Link Options", "link.circle")
        }
    }

    // MARK: Context menus

    private func contextMenu(for context: KeyboardBarContext) -> UIMenu {
        switch context {
        case .list: return UIMenu(title: "List", children: listMenuItems())
        case .table: return UIMenu(title: "Table", children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.tableMenuItems() ?? [])
        }])
        case .link(let link): return UIMenu(title: "Link", children: linkMenuItems(for: link))
        }
    }

    private func action(_ title: String, _ systemImage: String, _ command: EditorCommand, attributes: UIMenuElement.Attributes = []) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: systemImage), attributes: attributes) { [weak self] _ in
            self?.perform(command, changesText: true)
        }
    }

    private func listMenuItems() -> [UIMenuElement] {
        [
            UIMenu(options: .displayInline, children: [
                action("Indent", "increase.indent", .indent), action("Outdent", "decrease.indent", .outdent),
            ]),
            UIMenu(options: .displayInline, children: [
                action("Move Line Up", "arrow.up", .moveLinesUp), action("Move Line Down", "arrow.down", .moveLinesDown),
            ]),
            UIMenu(options: .displayInline, children: [
                action("Bulleted List", "list.bullet", .bulletList), action("Numbered List", "list.number", .numberedList),
                action("Checklist", "checklist", .task),
            ]),
        ]
    }

    /// The row and column commands of the cell at the cursor, in inline sections, as the table's own cell menu lists them.
    private func tableMenuItems() -> [UIMenuElement] {
        let note = readNote()
        guard let table = KeyboardBarTableContext.cell(at: note.selection.location, in: note.text, cache: tableContextCache) else { return [] }
        func items(_ placement: TableCellCommand.Placement) -> [UIMenuElement] {
            TableCellCommand.allCases.filter { command in command.placement == placement }.map { command in
                let isAvailable = command.isAvailable(at: table.position, in: table.table)
                let item = action(command.title, command.symbolName, .tableCell(command), attributes: isAvailable ? [] : .disabled)
                item.state = command.isChosen(at: table.position, in: table.table) ? .on : .off
                return item
            }
        }
        return [
            UIMenu(title: "Row", options: .displayInline, children: items(.rowMenu)),
            UIMenu(title: "Column", options: .displayInline, children: items(.columnMenu)),
            UIMenu(options: .displayInline, children: items(.topLevel)),
        ]
    }

    private func linkMenuItems(for link: LinkInText) -> [UIMenuElement] {
        var items: [UIMenuElement] = [
            UIAction(title: "Open Link", image: UIImage(systemName: "arrow.up.right")) { [weak self] _ in
                self?.perform(.followLink(.currentTab), changesText: false)
            },
        ]
        if case .note = link {
            items.append(UIAction(title: "Open in New Tab", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in
                self?.perform(.followLink(.newTab), changesText: false)
            })
        }
        let note = readNote()
        if MarkdownEditing.removingLink(at: note.selection.location, in: note.text) != nil {
            items.append(UIMenu(options: .displayInline, children: [action("Remove Link", "xmark.circle", .removeLink)]))
        }
        return items
    }
}
#endif
