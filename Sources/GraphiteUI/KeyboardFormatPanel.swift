/**
 * File: KeyboardFormatPanel.swift
 * -------------------------------
 * Layer: UI
 * Description: The iPhone's Aa panel, the first page of the writing panels: headings H1 to H5 and Body (in a maths span the
 *              maths symbols), the inline
 *              marks, Highlight with its colour and the text's colour, the lists with Outdent and Indent, Link, Embed, Math and
 *              Footnote, Delete and Return, each filled where it applies at the cursor.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// The Aa panel, laid out as Obsidian 1.16's: four rows of 40-point keys centred in the panel. Row one names the line's
/// level (H6 is still typed as `######`); row two the marks, then Highlight and the colour it writes, and the text's
/// colour and the colour it writes; row three the lists, their indentation and Delete; row four links, embeds, math, footnotes and Return. In a
/// maths span row one holds the maths symbols instead (`KeyboardMathSymbolRow`). Beside the block pad the panel leaves the
/// lists, their indentation, Delete and Return to it, and the marks and the colours take a row each, so the two stand
/// four rows high together.
final class KeyboardFormatPanel: UIView {
    private weak var owner: PhoneKeyboardBar?
    /// Body is level 0.
    private var headingKeys: [Int: KeyboardPanelKey] = [:]
    private var markKeys: [KeyboardBarMark: KeyboardPanelKey] = [:]
    private var listKeys: [KeyboardBarBlockKind: KeyboardPanelKey] = [:]
    private var outdentKey: KeyboardPanelKey?
    private var indentKey: KeyboardPanelKey?
    private var linkKey: KeyboardPanelKey?
    private var textColorKey: KeyboardPanelKey!
    private var colorDotKey: KeyboardPanelKey!
    private let textColorBar = UIView()
    private var highlightKey: KeyboardPanelKey!
    private var highlightColorDotKey: KeyboardPanelKey!
    private let highlightColorBar = UIView()
    /// Row one's two faces: the headings, and in a maths span the maths symbols (`KeyboardMathSymbolRow`).
    private var headingsRow: UIStackView?
    private var mathSymbolRow: KeyboardMathSymbolRow?
    private var shownState: KeyboardPanelState?
    private let rows = KeyboardPanelRowStack()
    var isBesideBlockPad = false {
        didSet { if isBesideBlockPad != oldValue { buildRows() } }
    }

    static let headingLevels = 1...5

    init(owner: PhoneKeyboardBar) {
        self.owner = owner
        super.init(frame: .zero)
        buildRows()
        rows.axis = .vertical
        rows.distribution = .fillEqually
        rows.spacing = KeyboardPanelMetrics.rowGap
        rows.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rows)
        // Four rows of keys at their height, centred; a short panel (a phone turned sideways) makes them shorter.
        let naturalHeight = rows.heightAnchor.constraint(equalToConstant: 4 * KeyboardPanelMetrics.keyHeight + 3 * KeyboardPanelMetrics.rowGap)
        naturalHeight.priority = .defaultHigh
        let width = rows.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * KeyboardPanelMetrics.sideInset)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            rows.centerXAnchor.constraint(equalTo: centerXAnchor), width,
            rows.widthAnchor.constraint(lessThanOrEqualToConstant: KeyboardPanelArrangement.widestPageAlone - 2 * KeyboardPanelMetrics.sideInset),
            rows.centerYAnchor.constraint(equalTo: centerYAnchor), naturalHeight,
            rows.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { nil }

    /// Fills what applies and fades what cannot, from the cursor's state.
    func show(_ state: KeyboardPanelState) {
        guard state != shownState else { return }
        shownState = state
        let selection = state.selection
        let level = selection.headingLevel ?? 0
        for (keyLevel, key) in headingKeys { key.isApplied = keyLevel == level }
        for (mark, key) in markKeys { key.isApplied = selection.marks.contains(mark) }
        for (kind, key) in listKeys { key.isApplied = selection.block == kind }
        outdentKey?.isEnabled = selection.lineMoves.contains(.left)
        indentKey?.isEnabled = selection.lineMoves.contains(.right)
        linkKey?.isApplied = selection.link != nil
        textColorKey.isApplied = selection.textColorHex != nil
        textColorKey.accessibilityValue = selection.textColorHex == nil ? nil : "Colored"
        highlightKey.accessibilityValue = selection.marks.contains(.highlight) ? (selection.highlightColor?.title ?? "Highlighted") : nil
        // Inside maths the headings give way to the maths symbols, which mean nothing anywhere else.
        let isInMath = selection.marks.contains(.inlineMath)
        mathSymbolRow?.isHidden = !isInMath
        headingsRow?.isHidden = isInMath
    }

    // MARK: Rows

    /// The rows made again with their keys, for the panel alone or beside the block pad.
    private func buildRows() {
        for row in rows.arrangedSubviews { row.removeFromSuperview() }
        listKeys = [:]
        outdentKey = nil
        indentKey = nil
        configureTextColorKeys()
        configureHighlightKeys()
        let arrangedRows = isBesideBlockPad ? [headingsOrMathSymbolsRow(), KeyboardPanelRow.make([.weighted(marksGroup(), weight: 1)]),
                                               KeyboardPanelRow.make([.weighted(colorsGroup(), weight: 1)]), insertionsRow()]
            : [headingsOrMathSymbolsRow(), marksRow(), listsRow(), insertionsRow()]
        for row in arrangedRows { rows.addArrangedSubview(row) }
        guard let state = shownState else { return }
        shownState = nil
        show(state)
    }

    /// Row one: the headings, with the maths symbols on top of them, shown instead while the cursor is in a maths span.
    private func headingsOrMathSymbolsRow() -> UIView {
        let container = UIView()
        let headings = makeHeadingsRow()
        let symbols = KeyboardMathSymbolRow { [weak self] symbol in self?.owner?.perform(.insertMath(symbol), changesText: true) }
        symbols.isHidden = true
        headingsRow = headings
        mathSymbolRow = symbols
        for row in [headings, symbols] as [UIView] {
            row.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(row)
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: container.leadingAnchor), row.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                row.topAnchor.constraint(equalTo: container.topAnchor), row.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        return container
    }

    private func makeHeadingsRow() -> UIStackView {
        // Each level a little smaller than the one above, as the headings are in the note.
        let sizes: [Int: (size: CGFloat, weight: UIFont.Weight)] = [1: (19, .bold), 2: (18, .bold), 3: (16, .semibold), 4: (15, .semibold), 5: (13, .semibold)]
        var parts: [KeyboardPanelRow.Part] = Self.headingLevels.map { level in
            let face = sizes[level] ?? (15, .semibold)
            let key = KeyboardPanelKey(.words("H\(level)", size: face.size, weight: face.weight), label: "Heading \(level)", shape: .plain) { [weak self] in
                self?.chooseHeading(level)
            }
            headingKeys[level] = key
            return KeyboardPanelRow.Part.weighted(key, weight: 1)
        }
        let body = KeyboardPanelKey(.words("Body", size: 16, weight: .regular), label: "Body", shape: .plain) { [weak self] in self?.chooseHeading(0) }
        body.accessibilityHint = "Makes the line body text."
        headingKeys[0] = body
        parts.append(.weighted(body, weight: 1.3))
        return KeyboardPanelRow.make(parts, spacing: 4)
    }

    private func marksRow() -> UIStackView {
        KeyboardPanelRow.make([.weighted(marksGroup(), weight: 4), .weighted(colorsGroup(), weight: 4)])
    }

    private func marksGroup() -> KeyboardPanelGroup { KeyboardPanelGroup([KeyboardBarMark.bold, .italic, .strikethrough, .code].map(markKey)) }

    private func colorsGroup() -> KeyboardPanelGroup { KeyboardPanelGroup([highlightKey, highlightColorDotKey, textColorKey, colorDotKey]) }

    private func listsRow() -> UIStackView {
        let lists: [(KeyboardBarBlockKind, EditorCommand)] = [(.bulletedList, .bulletList), (.numberedList, .numberedList), (.task, .task)]
        let listGroup = KeyboardPanelGroup(lists.map { kind, command in
            let key = KeyboardPanelKey(.symbol(kind.systemImage ?? ""), label: kind.title, shape: .inGroup) { [weak self] in
                self?.owner?.perform(command, changesText: true)
            }
            listKeys[kind] = key
            return key
        })
        let outdent = groupKey("decrease.indent", "Outdent", .outdent)
        let indent = groupKey("increase.indent", "Indent", .indent)
        outdentKey = outdent
        indentKey = indent
        let delete = KeyboardPanelKey(.symbol("delete.left"), label: "Delete", shape: .round, repeatsWhileHeld: true) { [weak self] in
            self?.owner?.perform(.key(.deleteBackward), changesText: true)
        }
        return KeyboardPanelRow.make([.weighted(listGroup, weight: 3), .weighted(KeyboardPanelGroup([outdent, indent]), weight: 2), .square(delete)])
    }

    private func insertionsRow() -> UIStackView {
        let link = groupKey("link", "Link", .insertMarkdownLink)
        link.accessibilityHint = "Makes a link to a web address."
        linkKey = link
        let embed = groupKey("rectangle.and.paperclip", "Embed", .insertEmbed)
        let math = groupKey("sum", "Math", .math)
        let footnote = groupKey("textformat.superscript", "Footnote", .insertFootnote)
        let groups: [KeyboardPanelRow.Part] = [.weighted(KeyboardPanelGroup([link, embed]), weight: 2),
                                               .weighted(KeyboardPanelGroup([math, footnote]), weight: 2)]
        if isBesideBlockPad { return KeyboardPanelRow.make(groups) }
        let returnKey = KeyboardPanelKey(.symbol("return"), label: "Return", shape: .round) { [weak self] in
            self?.owner?.perform(.key(.newLine), changesText: true)
        }
        return KeyboardPanelRow.make(groups + [.weighted(returnKey, weight: 1.6)])
    }

    private func markKey(_ mark: KeyboardBarMark) -> KeyboardPanelKey {
        let key = groupKey(mark.systemImage, mark.title, mark.command)
        markKeys[mark] = key
        return key
    }

    private func groupKey(_ systemImage: String, _ label: String, _ command: EditorCommand) -> KeyboardPanelKey {
        KeyboardPanelKey(.symbol(systemImage), label: label, shape: .inGroup) { [weak self] in self?.owner?.perform(command, changesText: true) }
    }

    /// A level other than the line's makes it that heading; Body takes a heading away (the heading command toggles the
    /// line's own level off); the line's own level again changes nothing.
    private func chooseHeading(_ level: Int) {
        let current = shownState?.selection.headingLevel
        if level == 0 {
            guard let current else { return }
            owner?.perform(.heading(current), changesText: true)
        } else if current != level {
            owner?.perform(.heading(level), changesText: true)
        }
    }

    // MARK: Highlight

    /// The Highlight key, the highlighter over a bar in the colour it writes, and the dot beside it, whose menu lists the
    /// theme's own colour (Default), the six highlight colours and Remove Highlight (`HighlightColorMenu`), as the text
    /// colour key and its dot do.
    private func configureHighlightKeys() {
        let mark = KeyboardBarMark.highlight
        highlightKey = KeyboardPanelKey(.symbol(mark.systemImage), label: mark.title, shape: .inGroup) { [weak self] in self?.owner?.toggleHighlight() }
        highlightKey.accessibilityHint = "Highlights the selection or the word in the colour beside it, or takes the highlight away."
        markKeys[.highlight] = highlightKey
        highlightColorBar.isUserInteractionEnabled = false
        highlightColorBar.layer.cornerRadius = 1.5
        highlightColorBar.translatesAutoresizingMaskIntoConstraints = false
        highlightKey.addSubview(highlightColorBar)
        NSLayoutConstraint.activate([
            highlightColorBar.centerXAnchor.constraint(equalTo: highlightKey.centerXAnchor),
            highlightColorBar.centerYAnchor.constraint(equalTo: highlightKey.centerYAnchor, constant: KeyboardPanelMetrics.scaled(12)),
            highlightColorBar.widthAnchor.constraint(equalToConstant: KeyboardPanelMetrics.scaled(13)),
            highlightColorBar.heightAnchor.constraint(equalToConstant: 3),
        ])
        highlightColorDotKey = KeyboardPanelKey(.symbol("circle.fill"), label: "Highlight Color", shape: .inGroup) {}
        highlightColorDotKey.accessibilityHint = "Chooses the highlight's color."
        highlightColorDotKey.showsMenuAsPrimaryAction = true
        highlightColorDotKey.preferredMenuElementOrder = .fixed
        highlightColorDotKey.menu = UIMenu(title: HighlightColorMenu.title, children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.highlightColorMenuItems() ?? [])
        }])
        showHighlightColor(owner?.chosenHighlightColor)
    }

    /// The colour the Highlight key writes, on its bar and its dot: the theme's own (Default) in Graphite's yellow.
    func showHighlightColor(_ color: HighlightColor?) {
        let swatch = (color ?? .yellow).swatch
        highlightColorBar.backgroundColor = swatch
        highlightColorDotKey.tint = swatch
        highlightColorDotKey.configuration?.image = UIImage(systemName: "circle.fill", withConfiguration: KeyboardPanelMetrics.symbolConfiguration(size: 17))
        highlightColorDotKey.accessibilityValue = color?.title ?? "Default"
    }

    /// The highlight colour dot's menu: the highlight's own colour ticked inside one, else the colour the key writes.
    private func highlightColorMenuItems() -> [UIMenuElement] {
        guard let owner else { return [] }
        let selection = shownState?.selection ?? .empty
        let isInHighlight = selection.marks.contains(.highlight)
        return HighlightColorMenu.elements(checked: .some(isInHighlight ? selection.highlightColor : owner.chosenHighlightColor), isInHighlight: isInHighlight,
                                           apply: { [weak owner] color in owner?.applyHighlightColor(color) },
                                           remove: { [weak owner] in owner?.perform(.highlight, changesText: true) })
    }

    // MARK: Text colour

    /// The text colour key, an A over a bar in the colour it writes, and the dot beside it, whose menu lists Graphite's
    /// colours (Settings › Colors) and Remove Color, as the editor's Color menu does. Both are faded while the Colors
    /// feature is off.
    private func configureTextColorKeys() {
        let hasColors = !(owner?.textColors ?? []).isEmpty
        textColorKey = KeyboardPanelKey(.symbol("character"), label: "Text Color", shape: .inGroup) { [weak self] in self?.owner?.toggleTextColor() }
        textColorKey.accessibilityHint = hasColors ? "Colors the selection or the word, or takes its color away." : "Turn on Colors in Settings to use it."
        textColorBar.isUserInteractionEnabled = false
        textColorBar.layer.cornerRadius = 1.5
        textColorBar.translatesAutoresizingMaskIntoConstraints = false
        textColorKey.addSubview(textColorBar)
        NSLayoutConstraint.activate([
            textColorBar.centerXAnchor.constraint(equalTo: textColorKey.centerXAnchor),
            textColorBar.centerYAnchor.constraint(equalTo: textColorKey.centerYAnchor, constant: KeyboardPanelMetrics.scaled(10)),
            textColorBar.widthAnchor.constraint(equalToConstant: KeyboardPanelMetrics.scaled(13)), textColorBar.heightAnchor.constraint(equalToConstant: 3),
        ])
        colorDotKey = KeyboardPanelKey(.symbol("circle.fill"), label: "Text Color Choice", shape: .inGroup) {}
        colorDotKey.accessibilityHint = textColorKey.accessibilityHint
        colorDotKey.showsMenuAsPrimaryAction = true
        colorDotKey.preferredMenuElementOrder = .fixed
        colorDotKey.menu = UIMenu(title: "Text Color", children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.textColorMenuItems() ?? [])
        }])
        textColorKey.isEnabled = hasColors
        colorDotKey.isEnabled = hasColors
        showTextColor(owner?.textColor)
    }

    /// The colour the text colour key writes, on its bar and its dot.
    func showTextColor(_ color: PaletteColor?) {
        let swatch = color.flatMap { color in ThemeColor(hex: color.hex) }.map(NoteThemeStyle.platformColor) ?? .tertiaryLabel
        textColorBar.backgroundColor = swatch
        colorDotKey.tint = swatch
        colorDotKey.configuration?.image = UIImage(systemName: "circle.fill", withConfiguration: KeyboardPanelMetrics.symbolConfiguration(size: 17))
        colorDotKey.accessibilityValue = color?.displayName
    }

    /// The colour dot's menu (`TextColorMenu`): the colour the key writes ticked, Other Color…, Add to Favorites and Remove Color.
    private func textColorMenuItems() -> [UIMenuElement] {
        guard let owner else { return [] }
        // The text's own colour ticked, else the one the key writes.
        let appliedHex = shownState?.selection.textColorHex
        return TextColorMenu.elements(colors: owner.textColors, checkedHex: appliedHex ?? owner.textColor?.hex,
                                      appliedHex: appliedHex, actions: owner.textColorMenuActions(presentingFrom: colorDotKey))
    }
}
#endif
