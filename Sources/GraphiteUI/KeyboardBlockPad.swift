/**
 * File: KeyboardBlockPad.swift
 * ----------------------------
 * Layer: UI
 * Description: The iPhone's block pad, the second page of the writing panels: a pad that moves and indents lines, the
 *              blocks to turn a line into or add below it, a cursor pad, the bin and selection mode, in which the two
 *              pads move a selection's edges; inside a table its row and column commands take the blocks' place.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */

#if canImport(UIKit)
import UIKit
import GraphiteCore

/// The block pad, laid out as Obsidian 1.16's Markdown Gamepad on a grid of key-sized cells: the line pad on the left
/// above selection mode and, a key apart, the bin, four rows of blocks in the middle, the cursor pad on the right with Delete in its
/// free corner, above Return. The left pad moves the selected lines (in a table, its row and column), the right pad the
/// cursor; in selection mode both are soft crosses that move the selection's start and its end, and the middle offers
/// Select Block, then Select All, and Copy.
final class KeyboardBlockPad: UIView {
    private weak var owner: PhoneKeyboardBar?
    private(set) var linePad: KeyboardDirectionPad!
    private(set) var cursorPad: KeyboardDirectionPad!
    private var binKey: KeyboardPanelKey!
    private var selectionModeKey: KeyboardPanelKey!
    private var selectBlockKey: KeyboardPanelKey!
    private var copyKey: KeyboardPanelKey!
    private var deleteKey: KeyboardPanelKey!
    private var returnKey: KeyboardPanelKey!
    private var blockKeys: [KeyboardBarBlockKind: KeyboardPanelKey] = [:]
    private var tableKeys: [TableCellCommand: UIButton] = [:]
    /// The middle's rows: the blocks, or a table's commands, one group a row.
    private var blockGroups: [KeyboardPanelGroup] = []
    private var tableGroups: [KeyboardPanelGroup] = []
    private var shownState: KeyboardPanelState?

    init(owner: PhoneKeyboardBar) {
        self.owner = owner
        super.init(frame: .zero)
        linePad = KeyboardDirectionPad(style: .separateKeys(symbols: KeyboardDirectionPad.lineMoveSymbols), labels: Self.lineMoveLabels) {
            [weak self] direction in self?.leftPadMoved(direction)
        }
        cursorPad = KeyboardDirectionPad(style: .softCross, labels: Self.cursorLabels) { [weak self] direction in self?.rightPadMoved(direction) }
        binKey = KeyboardPanelKey(.symbol("trash"), label: "Delete Block", shape: .round) { [weak self] in self?.binTapped() }
        selectionModeKey = KeyboardPanelKey(.symbol("character.textbox"), label: "Selection Mode", shape: .round) { [weak self] in
            self?.owner?.toggleSelectionMode()
        }
        deleteKey = KeyboardPanelKey(.symbol("delete.left"), label: "Delete", shape: .round, repeatsWhileHeld: true) { [weak self] in
            self?.owner?.perform(.key(.deleteBackward), changesText: true)
        }
        returnKey = KeyboardPanelKey(.symbol("return"), label: "Return", shape: .round) { [weak self] in
            self?.owner?.perform(.key(.newLine), changesText: true)
        }
        buildBlocksGrid()
        buildTableGrid()
        buildSelectionKeys()
        for view in [linePad, cursorPad, selectionModeKey, binKey, deleteKey, returnKey, selectBlockKey, copyKey] as [UIView] + blockGroups + tableGroups {
            view.translatesAutoresizingMaskIntoConstraints = true
            addSubview(view)
        }
        let leading: [UIView] = [linePad, selectionModeKey, binKey], trailing: [UIView] = [selectBlockKey, copyKey, cursorPad, deleteKey, returnKey]
        accessibilityElements = leading + blockGroups + tableGroups + trailing
    }

    required init?(coder: NSCoder) { nil }

    /// Shows the blocks, a table's commands or selection mode's keys, and enables what applies.
    func show(_ state: KeyboardPanelState) {
        guard state != shownState else { return }
        shownState = state
        let selection = state.selection
        let isInTable = selection.tableCell != nil
        for group in blockGroups { group.isHidden = state.isSelectionMode || isInTable }
        for group in tableGroups { group.isHidden = state.isSelectionMode || !isInTable }
        selectBlockKey.isHidden = !state.isSelectionMode
        copyKey.isHidden = !state.isSelectionMode
        selectionModeKey.isApplied = state.isSelectionMode
        binKey.isEnabled = !state.isSelectionMode || selection.hasSelection
        binKey.accessibilityLabel = state.isSelectionMode ? "Delete Selection" : "Delete Block"
        copyKey.isEnabled = selection.hasSelection
        selectBlockKey.setWords(state.selectsAllNext ? "Select All" : "Select Block")
        for (kind, key) in blockKeys { key.isApplied = selection.block == kind }
        for (command, key) in tableKeys {
            key.isEnabled = state.availableTableCommands.contains(command)
            (key as? KeyboardPanelKey)?.isApplied = state.chosenTableCommands.contains(command)
        }
        showPads(state)
    }

    private func showPads(_ state: KeyboardPanelState) {
        let selection = state.selection
        linePad.setStyle(state.isSelectionMode ? .softCross : .separateKeys(symbols: KeyboardDirectionPad.lineMoveSymbols))
        if state.isSelectionMode {
            linePad.relabel(Self.edgeLabels(of: .start))
            cursorPad.relabel(Self.edgeLabels(of: .end))
            for key in linePad.keys.values { key.isEnabled = true }
            return
        }
        cursorPad.relabel(Self.cursorLabels)
        if selection.tableCell != nil {
            linePad.relabel(Self.tableMoveLabels)
            for (direction, key) in linePad.keys { key.isEnabled = state.availableTableCommands.contains(Self.tableMove(direction)) }
        } else {
            linePad.relabel(Self.lineMoveLabels)
            for (direction, key) in linePad.keys { key.isEnabled = selection.lineMoves.contains(direction) }
        }
    }

    // MARK: Pads and bin

    private func leftPadMoved(_ direction: TextMoveDirection) {
        guard let owner, let state = shownState else { return }
        if state.isSelectionMode { return owner.perform(.key(.moveSelectionEdge(.start, direction)), changesText: false) }
        if state.selection.tableCell != nil { return owner.perform(.tableCell(Self.tableMove(direction)), changesText: true) }
        let command: EditorCommand
        switch direction {
        case .up: command = .moveLinesUp
        case .down: command = .moveLinesDown
        case .left: command = .outdent
        case .right: command = .indent
        }
        owner.perform(command, changesText: true)
    }

    private func rightPadMoved(_ direction: TextMoveDirection) {
        let isSelectionMode = shownState?.isSelectionMode ?? false
        owner?.perform(.key(isSelectionMode ? .moveSelectionEdge(.end, direction) : .moveCursor(direction)), changesText: false)
    }

    private func binTapped() {
        owner?.perform(shownState?.isSelectionMode == true ? .deleteSelection : .deleteBlock, changesText: true)
    }

    private static func tableMove(_ direction: TextMoveDirection) -> TableCellCommand {
        switch direction {
        case .up: .moveRowUp
        case .down: .moveRowDown
        case .left: .moveColumnLeft
        case .right: .moveColumnRight
        }
    }

    static let lineMoveLabels: [TextMoveDirection: String] = [.up: "Move Line Up", .down: "Move Line Down", .left: "Outdent", .right: "Indent"]
    static let cursorLabels: [TextMoveDirection: String] = [.up: "Cursor Up", .down: "Cursor Down", .left: "Cursor Left", .right: "Cursor Right"]
    static let tableMoveLabels: [TextMoveDirection: String] = [.up: "Move Row Up", .down: "Move Row Down", .left: "Move Column Left",
                                                               .right: "Move Column Right"]

    static func edgeLabels(of edge: SelectionEdge) -> [TextMoveDirection: String] {
        let name = edge == .start ? "Selection Start" : "Selection End"
        return [.up: "\(name) Up", .down: "\(name) Down", .left: "\(name) Left", .right: "\(name) Right"]
    }

    // MARK: Middle

    /// The lists, a code block and a fold, a quote, a callout and a drawing, a math block, an embedded file and a table.
    private func buildBlocksGrid() {
        let lists: [(KeyboardBarBlockKind, EditorCommand)] = [(.bulletedList, .bulletList), (.numberedList, .numberedList), (.task, .task)]
        let listKeys = lists.map { kind, command in blockKey(kind, command) }
        let drawingKey = key("pencil", "Drawing", .draw, changesText: false)
        drawingKey.tint = owner?.accent
        drawingKey.isEnabled = owner?.actions.draw != nil
        let groups: [[UIButton]] = [
            listKeys,
            [key("curlybraces", "Code Block", .insertCodeBlock), key("chevron.up.chevron.down", "Fold", .toggleFold, changesText: false)],
            [blockKey(.quote, .quote), key("text.bubble", "Callout", .insertCallout), drawingKey],
            [key("x.squareroot", "Math Block", .insertMathBlock), key("doc.text", "Embedded File", .insertEmbedBlock),
             key("tablecells", "Table", .insertTable)],
        ]
        blockGroups = groups.map(KeyboardPanelGroup.init)
    }

    /// Today's Table Options in the blocks' place: adding and deleting rows and columns, aligning the column,
    /// duplicating, and sorting; the left pad moves the row and the column.
    private func buildTableGrid() {
        func tableKey(_ command: TableCellCommand, _ symbol: String? = nil) -> UIButton {
            let key = KeyboardPanelKey(.symbol(symbol ?? command.symbolName), label: command.title.titleCased, shape: .inGroup) { [weak self] in
                self?.owner?.perform(.tableCell(command), changesText: true)
            }
            tableKeys[command] = key
            return key
        }
        let sortKey = KeyboardPanelKey(.symbol("arrow.up.arrow.down"), label: "Sort by Column", shape: .inGroup) {}
        sortKey.showsMenuAsPrimaryAction = true
        // Sorting needs two rows of the body, as both orders do.
        tableKeys[.sortAscending] = sortKey
        sortKey.menu = UIMenu(title: "Sort by Column", children: [TableCellCommand.sortAscending, .sortDescending].map { command in
            UIAction(title: command.title.titleCased, image: UIImage(systemName: command.symbolName)) { [weak self] _ in
                self?.owner?.perform(.tableCell(command), changesText: true)
            }
        })
        let groups: [[UIButton]] = [
            [tableKey(.addRowAbove), tableKey(.addRowBelow), tableKey(.deleteRow, "minus.rectangle")],
            [tableKey(.addColumnToTheLeft), tableKey(.addColumnToTheRight), tableKey(.deleteColumn, "minus.square")],
            [tableKey(.alignLeft), tableKey(.alignCenter), tableKey(.alignRight)],
            [tableKey(.duplicateRow, "plus.rectangle.on.rectangle"), tableKey(.duplicateColumn), sortKey],
        ]
        tableGroups = groups.map(KeyboardPanelGroup.init)
    }

    private func buildSelectionKeys() {
        selectBlockKey = KeyboardPanelKey(.words("Select Block", size: 15, weight: .regular), label: "Select Block", shape: .round) { [weak self] in
            self?.owner?.selectBlockOrAll()
        }
        copyKey = KeyboardPanelKey(.words("Copy", size: 15, weight: .regular), label: "Copy", shape: .round) { [weak self] in
            self?.owner?.perform(.key(.copySelection), changesText: false)
        }
    }

    private func key(_ symbol: String, _ label: String, _ command: EditorCommand, changesText: Bool = true) -> KeyboardPanelKey {
        KeyboardPanelKey(.symbol(symbol), label: label, shape: .inGroup) { [weak self] in self?.owner?.perform(command, changesText: changesText) }
    }

    private func blockKey(_ kind: KeyboardBarBlockKind, _ command: EditorCommand) -> KeyboardPanelKey {
        let blockKey = key(kind.systemImage ?? "", kind.title, command)
        blockKeys[kind] = blockKey
        return blockKey
    }

    // MARK: Layout

    /// The grid: four rows of key-sized cells with the rows' gap between them, three cells to a pad, the pads at the
    /// sides and the blocks centred, the whole centred in the page. A short page (a phone turned sideways) makes the
    /// cells smaller rather than cutting rows; a page wider than a phone keeps the grid in its middle.
    override func layoutSubviews() {
        super.layoutSubviews()
        let margin = max(0, bounds.width - KeyboardPanelArrangement.widestPageAlone) / 2
        let area = bounds.insetBy(dx: margin + KeyboardPanelMetrics.sideInset, dy: 2)
        guard area.width > 0, area.height > 0 else { return }
        let gap = min(KeyboardPanelMetrics.rowGap, area.height * 0.05)
        let cell = min(KeyboardPanelMetrics.keyHeight, (area.height - 3 * gap) / 4, (area.width - 2 * gap) / 9).rounded(.down)
        let top = (area.midY - (4 * cell + 3 * gap) / 2).rounded()
        func rowY(_ row: Int) -> CGFloat { top + CGFloat(row) * (cell + gap) }
        // The pads sit in the middle of the first three rows.
        let padTop = (rowY(0) + rowY(2) + cell) / 2 - 1.5 * cell
        linePad.frame = CGRect(x: area.minX, y: padTop, width: 3 * cell, height: 3 * cell)
        cursorPad.frame = CGRect(x: area.maxX - 3 * cell, y: padTop, width: 3 * cell, height: 3 * cell)
        // Selection Mode at the line pad's first column and the bin at its last, a cell apart: the two sat side by side in
        // one capsule, and a tap meant for Selection Mode could delete a block (the iPhone review of 2026-12-03).
        selectionModeKey.frame = CGRect(x: area.minX, y: rowY(3), width: cell, height: cell)
        binKey.frame = CGRect(x: area.minX + 2 * cell, y: rowY(3), width: cell, height: cell)
        deleteKey.frame = CGRect(x: area.maxX - cell, y: rowY(2), width: cell, height: cell)
        returnKey.frame = CGRect(x: area.maxX - 2.2 * cell, y: rowY(3), width: 2.2 * cell, height: cell)
        let middleX = area.midX - 1.5 * cell
        for groups in [blockGroups, tableGroups] {
            for (row, group) in groups.enumerated() {
                let width = CGFloat(group.keys.count) * cell
                group.frame = CGRect(x: area.midX - width / 2, y: rowY(row), width: width, height: cell)
            }
        }
        selectBlockKey.frame = CGRect(x: middleX, y: rowY(2), width: 3 * cell, height: cell)
        copyKey.frame = CGRect(x: middleX, y: rowY(3), width: 3 * cell, height: cell)
    }
}

private extension String {
    /// "Add row above" as "Add Row Above", the title case of the panel's other keys.
    var titleCased: String { capitalized(with: Locale(identifier: "en_US_POSIX")) }
}
#endif
