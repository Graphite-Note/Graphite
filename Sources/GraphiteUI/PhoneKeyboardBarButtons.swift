/**
 * File: PhoneKeyboardBarButtons.swift
 * -----------------------------------
 * Layer: UI
 * Description: The seven buttons of the iPhone's keyboard bar: what each shows and does, the block button that names
 *              the block at the cursor, Undo and Redo faded while they have nothing to do, Aa and the block button lit while
 *              their panel shows, and Link to Note's menu on a link.
 *
 * Authors: Bahey Shalash
 * Version: 0.7
 * Date: 24/12/2026
 */

import Foundation

/// The bar's buttons, in their fixed order.
enum PhoneKeyboardBarButton: CaseIterable {
    case attach, commands, linkToNote, undo, redo, format, blocks

    var title: String {
        switch self {
        case .attach: "Attach"
        case .commands: "Commands"
        case .linkToNote: "Link to Note"
        case .undo: "Undo"
        case .redo: "Redo"
        case .format: "Format"
        case .blocks: "Blocks"
        }
    }

    /// The symbol; the block button's follows the block at the cursor (`KeyboardBarBlockKind`).
    var systemImage: String {
        switch self {
        case .attach: "paperclip"
        case .commands: "command"
        case .linkToNote: "link.badge.plus"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .format: "textformat"
        case .blocks: "paragraphsign"
        }
    }

    /// What a long press on the button says, and its VoiceOver hint.
    var explanation: ControlExplanation {
        switch self {
        case .attach: .add
        case .commands: .commands
        case .linkToNote: .linkToNote
        case .undo: .undo
        case .redo: .redo
        case .format: .format
        case .blocks: .blocks
        }
    }

    /// The panel page the button shows, for Aa and the block button.
    var panelPage: KeyboardPanelPage? {
        switch self {
        case .format: .format
        case .blocks: .blocks
        case .attach, .commands, .linkToNote, .undo, .redo: nil
        }
    }
}

#if canImport(UIKit)
import UIKit
import GraphiteCore

extension PhoneKeyboardBar {
    /// A button of the bar's height in the label colour; lit while its panel shows, its symbol takes the accent on a pale
    /// capsule of the accent, as Obsidian lights the panel's button.
    static func makeBarButton(title: String, systemImage: String, accent: UIColor) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: systemImage, withConfiguration: barSymbol)
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .zero
        configuration.cornerStyle = .capsule
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = title
        button.largeContentTitle = title
        button.showsLargeContentViewer = true
        button.toolTip = title
        button.translatesAutoresizingMaskIntoConstraints = false
        button.configurationUpdateHandler = { button in
            guard var configuration = button.configuration else { return }
            let foreground: UIColor = !button.isEnabled ? .tertiaryLabel : (button.isSelected ? accent : .label)
            KeyboardPanelColors.paint(&configuration, foreground: foreground)
            configuration.background.backgroundColor = button.isSelected ? accent.withAlphaComponent(0.16) : .clear
            button.configuration = configuration
        }
        NSLayoutConstraint.activate([button.widthAnchor.constraint(greaterThanOrEqualToConstant: 40), button.heightAnchor.constraint(equalToConstant: 40)])
        return button
    }

    /// The bar's symbols: regular weight at a small size, as Obsidian's bar draws them.
    static let barSymbol = UIImage.SymbolConfiguration(pointSize: 16, weight: .regular)

    func makeButton(_ button: PhoneKeyboardBarButton) -> UIButton {
        let view = Self.makeBarButton(title: button.title, systemImage: button.systemImage, accent: accent)
        // A held button shows what it does and is not pressed; one whose long press opens a menu (Attach, Undo, Redo, Link
        // to Note on a link) keeps its menu.
        ControlExplanations.shared.explain(view, with: button.explanation)
        switch button {
        case .attach:
            view.showsMenuAsPrimaryAction = true
            // Photos stays at the top, as listed, though the menu opens upwards from the keyboard.
            view.preferredMenuElementOrder = .fixed
            view.menu = NoteAddMenuButton.addMenu(actions: actions, run: { [weak self] command in self?.perform(command, changesText: true) }) { [weak self] in
                self?.playHaptic()
            }
        case .commands:
            view.isEnabled = actions.openCommandPalette != nil
            view.addAction(UIAction { [weak self] _ in
                self?.feedback.click()
                self?.actions.openCommandPalette?()
            }, for: .primaryActionTriggered)
        case .linkToNote:
            view.preferredMenuElementOrder = .fixed
            view.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.perform(self.showsTabKey ? .mathSnippet(.tab) : .insertWikilink, changesText: true)
            }, for: .primaryActionTriggered)
        case .undo:
            view.addAction(UIAction { [weak self] _ in self?.perform(.undo, changesText: true) }, for: .primaryActionTriggered)
            view.menu = movingThroughChangesMenu(from: view)
        case .redo:
            view.addAction(UIAction { [weak self] _ in self?.perform(.redo, changesText: true) }, for: .primaryActionTriggered)
            view.menu = movingThroughChangesMenu(from: view)
        case .format, .blocks:
            guard let page = button.panelPage else { break }
            view.addAction(UIAction { [weak self] _ in self?.togglePanel(page) }, for: .primaryActionTriggered)
        }
        return view
    }

    /// The block button's symbol and Link to Note's menu, for the block and the link at the cursor.
    func showState() {
        showBlock(state.block)
        showLink(state.link)
        updateUndoAndRedo()
        lightPanelButtons()
    }

    /// The block button names the block at the cursor: ¶, H1 to H6 in words, a list, a quote or a table.
    private func showBlock(_ block: KeyboardBarBlockKind) {
        guard let button = buttons[.blocks] else { return }
        if let level = block.headingLevel {
            var title = AttributedString("H\(level)")
            title.font = UIFont.systemFont(ofSize: 17, weight: .medium)
            button.configuration?.attributedTitle = title
            button.configuration?.image = nil
        } else {
            button.configuration?.attributedTitle = nil
            button.configuration?.image = UIImage(systemName: block.systemImage ?? PhoneKeyboardBarButton.blocks.systemImage,
                                                  withConfiguration: Self.barSymbol)
        }
        button.accessibilityValue = block.title
        button.setNeedsUpdateConfiguration()
    }

    /// On a link, Link to Note offers the link's own commands instead: Open Link, Open in New Tab for a note, Remove Link.
    private func showLink(_ link: LinkInText?) {
        guard let button = buttons[.linkToNote] else { return }
        if showsTabKey {
            return MathSnippetTabKey.show(on: button, symbol: Self.barSymbol) { [weak self] command in self?.perform(command, changesText: true) }
        }
        button.showsMenuAsPrimaryAction = link != nil
        button.menu = link.map { link in UIMenu(title: "Link", children: linkMenuItems(for: link)) }
        button.accessibilityLabel = link == nil ? PhoneKeyboardBarButton.linkToNote.title : "Link Options"
        button.configuration?.image = UIImage(systemName: link == nil ? PhoneKeyboardBarButton.linkToNote.systemImage : "link",
                                              withConfiguration: Self.barSymbol)
        button.setNeedsUpdateConfiguration()
    }

    /// The vault's palette as it is now; empty while Colors is off.
    var textColors: [PaletteColor] { actions.readTextColors?() ?? actions.textColors ?? [] }

    /// The colour the Aa panel's text colour key writes: the one chosen last, a palette's colour or one picked with Other
    /// Color…, else the palette's first.
    var textColor: PaletteColor? {
        let palette = textColors
        guard !palette.isEmpty else { return nil }
        if let chosenTextColorHex {
            return palette.first { color in TextColorMenu.sameColor(color.hex, chosenTextColorHex) } ?? PaletteColor(name: "", hex: chosenTextColorHex)
        }
        return palette.first
    }

    /// What the text colour menu's items do: a colour is remembered for the key and given to the selection or the word;
    /// Other Color… opens the system colour picker from `view` and colours the text once with what is picked; Add to
    /// Favorites saves the text's colour in Settings › Colors.
    func textColorMenuActions(presentingFrom view: UIView) -> TextColorMenu.Actions {
        TextColorMenu.Actions(apply: { [weak self] hex in self?.applyTextColor(hex: hex) },
                              remove: { [weak self] in self?.removeTextColor() },
                              pickOtherColor: { [weak self, weak view] startingHex in
            guard let self, let view else { return }
            let isForTableCell = self.editedTableCell() != nil
            OtherColorPicker.present(from: view, startingHex: startingHex) { [weak self] hex in
                // A cell no longer edited is not coloured, nor the note at its own cursor.
                guard let self, !isForTableCell || self.editedTableCell() != nil else { return }
                self.applyTextColor(hex: hex)
            }
        }, addToFavorites: actions.addTextColor)
    }

    /// The palette's colours by name, so a colour written by name (`~={red}…=~`) is found as Obsidian's plugin finds it.
    var paletteHexByName: [String: String] {
        Dictionary(textColors.map { color in (color.name, color.hex) }, uniquingKeysWith: { firstHex, _ in firstHex })
    }

    /// The text colour key: the selection or the word at the cursor in the colour, or, on coloured text, its colour
    /// taken away.
    func toggleTextColor() {
        if state.textColorHex != nil { return perform(.textColor(hex: nil, paletteHexByName: paletteHexByName), changesText: true) }
        guard let textColor else { return }
        perform(.textColor(hex: textColor.hex, paletteHexByName: paletteHexByName), changesText: true)
    }

    /// A colour chosen from the text colour's menu: remembered for the key, and given to the selection or the word.
    func applyTextColor(hex: String) {
        chosenTextColorHex = hex
        perform(.textColor(hex: hex, paletteHexByName: paletteHexByName), changesText: true)
    }

    /// The Aa panel's Highlight key: the selection or the word at the cursor highlighted in the colour chosen last, or,
    /// in a highlight, the highlight taken away.
    func toggleHighlight() {
        perform(state.marks.contains(.highlight) ? .highlight : .highlightColor(chosenHighlightColor), changesText: true)
    }

    /// A colour chosen from the highlight colour's menu: remembered for the key, and given to the selection or the word,
    /// or to the highlight the cursor is in (one of that colour already is taken away).
    func applyHighlightColor(_ color: HighlightColor?) {
        chosenHighlightColor = color
        perform(.highlightColor(color), changesText: true)
    }

    /// The text colour menu's Remove Color.
    func removeTextColor() {
        perform(.textColor(hex: nil, paletteHexByName: paletteHexByName), changesText: true)
    }

    func updateUndoAndRedo() {
        let history = history()
        // What is typed in a table's cell is not in the note's history until the cell is left.
        let hasUndo = history?.canUndo ?? true || editedTableCell() != nil
        let hasRedo = history?.canRedo ?? true
        if buttons[.undo]?.isEnabled != hasUndo { buttons[.undo]?.isEnabled = hasUndo }
        if buttons[.redo]?.isEnabled != hasRedo { buttons[.redo]?.isEnabled = hasRedo }
    }

    /// Aa or the block button lights while its page stands in the keyboard's place, both while both pages do.
    func lightPanelButtons() {
        for button in [PhoneKeyboardBarButton.format, .blocks] {
            let isLit = showsBothPanels || (shownPanel != nil && shownPanel == button.panelPage)
            buttons[button]?.isSelected = isLit
        }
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
            items.append(UIMenu(options: .displayInline, children: [
                UIAction(title: "Remove Link", image: UIImage(systemName: "xmark.circle")) { [weak self] _ in
                    self?.perform(.removeLink, changesText: true)
                },
            ]))
        }
        return items
    }
}

extension PhoneKeyboardBar {
    /// Undo's and Redo's long press: Move Through Changes…, the scrubber the toolbar's buttons open.
    func movingThroughChangesMenu(from view: UIButton) -> UIMenu {
        UIMenu(children: [UIAction(title: "Move Through Changes…", image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self, weak view] _ in
            guard let self, let view, let availability = self.undoAvailability else { return }
            UndoHistoryScrubberPopover.present(availability: availability, from: view)
        }])
    }
}
#endif
