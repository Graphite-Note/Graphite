/**
 * File: TableCellFieldEditing.swift
 * ---------------------------------
 * Layer: UI
 * Description: A Live Preview table cell's undo manager, which undoes the note, and on the Mac its own field editor, which takes the
 *              Edit menu's clipboard items and a fourth click to the table, and the Format and Insert menus' commands on the
 *              cell's text.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 18/11/2026
 */

import Foundation
#if os(macOS)
import AppKit
import GraphiteCore
import SwiftUI
#endif

/// A table cell's undo manager: it records no typing, and its undo and redo are the note's
/// (`TableCellTextView.cellUndoManager`, `TableCellMacTextField.cellUndoManager`).
final class TableCellUndoManager: UndoManager {
    private let undoInNote: (_ isRedo: Bool) -> Void

    init(undoInNote: @escaping (_ isRedo: Bool) -> Void) {
        self.undoInNote = undoInNote
        super.init()
        disableUndoRegistration()
    }

    override var canUndo: Bool { true }
    override var canRedo: Bool { true }
    override func undo() { undoInNote(false) }
    override func redo() { undoInNote(true) }
}

#if os(macOS)
/// The cell of a table cell's field on the Mac, which edits with a `TableCellFieldEditor`.
final class TableCellMacTextFieldCell: NSTextFieldCell {
    private lazy var tableFieldEditor: TableCellFieldEditor = {
        let editor = TableCellFieldEditor()
        editor.isFieldEditor = true
        return editor
    }()

    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        tableFieldEditor.tableField = controlView as? TableCellMacTextField
        return tableFieldEditor
    }
}

/// The field editor of a table cell's field on the Mac. AppKit sends the Edit menu's Copy, Cut
/// and Paste, and the clicks after the first, to the field editor, not to the field: with cells selected and no text, Copy and
/// Cut were dimmed and Paste pasted text into the cell. They go to the table's cells here, as
/// the field's ⌘C, ⌘X and ⌘V do (`TableCellMacTextField.performKeyEquivalent`).
final class TableCellFieldEditor: NSTextView {
    weak var tableField: TableCellMacTextField?

    /// A fourth click on the edited cell selects the table, as on any other cell: the clicks
    /// after the first reach this editor, not the table's layer, which counts them elsewhere.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 4, let tableField {
            tableField.actions.selectAllCells()
            return
        }
        super.mouseDown(with: event)
    }

    override func copy(_ sender: Any?) {
        if tableField?.actions.copyCells(false) != true { super.copy(sender) }
    }

    override func cut(_ sender: Any?) {
        if tableField?.actions.copyCells(true) != true { super.cut(sender) }
    }

    override func paste(_ sender: Any?) {
        if tableField?.actions.pasteCells() != true { super.paste(sender) }
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        let clipboardActions: [Selector] = [#selector(copy(_:)), #selector(cut(_:)), #selector(paste(_:))]
        if let action = item.action, clipboardActions.contains(action), tableField?.actions.hasCellSelection() == true { return true }
        return super.validateUserInterfaceItem(item)
    }

    /// Runs a formatting command on the cell's text, as typing changes it. False for a command for whole lines or
    /// blocks, which a cell does not hold.
    @discardableResult
    func runInCell(_ command: EditorCommand) -> Bool {
        switch command {
        case .wrap, .highlightColor, .textColor, .insertWikilink, .insertMarkdownLink, .insertTag, .insertMath: break
        default: return false
        }
        if let edit = MarkdownEditing.edit(for: command, in: string as NSString, selection: selectedRange(), indentUnit: "") { applyInCell(edit) }
        return true
    }

    /// Writes the cell's text in a palette colour, or the colour's name when no text is selected, as the note's Color menu does.
    func insertColorInCell(hex: String, placeholder: String) {
        let text = string as NSString, selection = selectedRange()
        if let recolored = HTMLColorSpans.recoloring(in: text, selection: selection, hex: hex) { return applyInCell(recolored) }
        let replacement = "~={\(hex)}\(selection.length > 0 ? text.substring(with: selection) : placeholder)=~"
        applyInCell(MarkdownTextEdit(range: selection, replacement: replacement,
                                     selectionAfter: NSRange(location: selection.location + replacement.utf16.count, length: 0)))
    }

    /// Selected cells are not typed into, and text being composed is the input method's.
    private func applyInCell(_ edit: MarkdownTextEdit) {
        guard !hasMarkedText(), tableField?.actions.hasCellSelection() == false else { return }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selectionAfter)
    }
}

extension EditorContextMenuActions {
    /// These actions for the menu bar's and the toolbar's Format and Insert menus, which are open to a table's cell too.
    /// The note keeps the cursor it had before the cell was edited, often out of sight, and the menus wrote there: while
    /// one of the note's cells has the keyboard, formatting goes to the cell's text, a command for whole paragraphs does
    /// nothing, and what cannot go in a cell goes below the table.
    @MainActor
    func followingEditedTableCell(in blockViews: RenderedBlockViewsOfNote, paletteHexByName: [String: String],
                                  firstResponder: @escaping @MainActor () -> NSResponder? = { NSApp?.keyWindow?.firstResponder }) -> EditorContextMenuActions {
        let editedCell: @MainActor () -> (text: TableCellFieldEditor, table: LivePreviewTableEditor)? = { [weak blockViews] in
            guard let table = blockViews?.tableCellCommandTarget?.editor, table.editingCell != nil,
                  let text = firstResponder() as? TableCellFieldEditor else { return nil }
            return (text, table)
        }
        let noteActions = self
        var insertTemplate: (() -> Void)?
        if let template {
            insertTemplate = {
                editedCell()?.table.leaveTable(.after)
                template()
            }
        }
        var actions = EditorContextMenuActions(
            run: { command in
                guard let cell = editedCell() else { return noteActions.run(command) }
                cell.text.runInCell(command)
            },
            noteState: noteState,
            apply: { edit in if editedCell() == nil { noteActions.apply(edit) } },
            insertBlock: { block in
                editedCell()?.table.leaveTable(.after)
                noteActions.insertBlock(block)
            },
            colors: colors,
            insertColor: { hex, placeholder in
                guard let cell = editedCell() else { return noteActions.insertColor(hex, placeholder) }
                cell.text.insertColorInCell(hex: hex, placeholder: placeholder)
            },
            linkToNote: {
                editedCell()?.table.leaveTable(.after)
                noteActions.linkToNote()
            },
            template: insertTemplate,
            offersBase: offersBase, addToFavorites: addToFavorites, addIcon: addIcon, addCover: addCover)
        actions.leaveEditedTableCell = { editedCell()?.table.leaveTable(.after) }
        if let pickOtherColor {
            actions.pickOtherColor = {
                guard let cell = editedCell() else { return pickOtherColor() }
                MacMarkupColorPanel.shared.open(with: .gray) { [weak text = cell.text] chosen in
                    // The colour panel stays open; a cell no longer edited is not coloured.
                    guard let text, text.tableField?.currentEditor() === text, let hex = Color(nsColor: chosen).sRGBHex else { return }
                    text.runInCell(.textColor(hex: hex, paletteHexByName: paletteHexByName))
                }
            }
        }
        if let chooseBaseEmbed {
            actions.chooseBaseEmbed = {
                editedCell()?.table.leaveTable(.after)
                chooseBaseEmbed()
            }
        }
        return actions
    }
}
#endif
