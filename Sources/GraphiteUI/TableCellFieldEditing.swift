/**
 * File: TableCellFieldEditing.swift
 * ---------------------------------
 * Layer: UI
 * Description: A Live Preview table cell's undo manager, which undoes the note, the Format and Insert menus' commands on the
 *              text of the cell being edited, and on the Mac its own field editor, which takes the Edit menu's clipboard
 *              items and a fourth click to the table.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import Foundation
import GraphiteCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The text view a table's cell is edited in.
#if os(macOS)
typealias TableCellTextEditor = TableCellFieldEditor
#else
typealias TableCellTextEditor = TableCellTextView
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

    /// How far in from each side the text of a cell being edited is laid out, which is what AppKit's field reaches beyond the
    /// width it is given.
    static let fieldEditorTextInset: CGFloat = 2

    /// AppKit lays out centred text twice as far in: a word that made its column as wide as it is, such as "Name" in the
    /// header, was broken in two as its cell was clicked, and the table grew by a line.
    private func layOutTextToTheEdges(of editor: NSText) {
        (editor as? NSTextView)?.textContainer?.lineFragmentPadding = Self.fieldEditorTextInset
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: rect, in: controlView, editor: editor, delegate: delegate, start: start, length: length)
        layOutTextToTheEdges(of: editor)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: rect, in: controlView, editor: editor, delegate: delegate, event: event)
        layOutTextToTheEdges(of: editor)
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

    /// The table's row and column commands first, as on a cell not being edited: a command from that menu leaves its cell
    /// being edited, and the next right-click there offered the text's commands only.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let menu = super.menu(for: event) else { return nil }
        var ancestor = superview
        while let view = ancestor, !(view is RenderedBlockHostingView) { ancestor = view.superview }
        let tableItems = (ancestor as? RenderedBlockHostingView)?.contentMenuItems(for: event) ?? []
        guard !tableItems.isEmpty else { return menu }
        for (index, item) in (tableItems + [.separator()]).enumerated() { menu.insertItem(item, at: index) }
        return menu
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

    /// Selected cells are not typed into, and text being composed is the input method's.
    fileprivate func applyInCell(_ edit: MarkdownTextEdit) {
        guard !hasMarkedText(), tableField?.actions.hasCellSelection() == false else { return }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selectionAfter)
    }

    fileprivate func pickOtherColor(paletteHexByName: [String: String]) {
        MacMarkupColorPanel.shared.open(with: .gray) { [weak self] chosen in
            // The colour panel stays open; a cell no longer edited is not coloured.
            guard let self, self.tableField?.currentEditor() === self, let hex = Color(nsColor: chosen).sRGBHex else { return }
            self.runInCell(.textColor(hex: hex, paletteHexByName: paletteHexByName))
        }
    }
}

private extension TableCellFieldEditor {
    var cellText: NSString { string as NSString }
    var cellSelection: NSRange { selectedRange() }
}
#else
extension TableCellTextView {
    fileprivate var cellText: NSString { text as NSString }
    fileprivate var cellSelection: NSRange { selectedRange }

    /// Selected cells are not typed into, and text being composed is the input method's.
    fileprivate func applyInCell(_ edit: MarkdownTextEdit) {
        guard markedTextRange == nil, !actions.hasCellSelection(),
              let start = position(from: beginningOfDocument, offset: edit.range.location),
              let end = position(from: start, offset: edit.range.length), let replacedRange = textRange(from: start, to: end) else { return }
        replace(replacedRange, withText: edit.replacement)
        selectedRange = edit.selectionAfter
        // The table takes the text from its delegate, which UIKit need not tell of a change made in code.
        delegate?.textViewDidChange?(self)
    }

    fileprivate func pickOtherColor(paletteHexByName: [String: String]) {
        OtherColorPicker.present(from: self, startingHex: nil) { [weak self] hex in
            // A cell no longer edited is not coloured, nor the note at its own cursor.
            guard let self, self.isFirstResponder else { return }
            self.runInCell(.textColor(hex: hex, paletteHexByName: paletteHexByName))
        }
    }
}

extension RenderedBlockViewsOfNote {
    /// The table cell of the note that has the keyboard: its text and its table. Nil while the note's own text has it.
    var editedTableCell: (text: TableCellTextView, table: LivePreviewTableEditor)? {
        guard let table = tableCellCommandTarget?.editor, table.editingCell != nil,
              let text = TableCellTextField.focusedField, text.isFirstResponder else { return nil }
        return (text, table)
    }
}
#endif

extension TableCellTextEditor {
    /// Runs a formatting command on the cell's text, as typing changes it. False for a command for whole lines or
    /// blocks, which a cell does not hold.
    @discardableResult
    func runInCell(_ command: EditorCommand) -> Bool {
        switch command {
        case .wrap, .highlightColor, .textColor, .insertWikilink, .insertMarkdownLink, .insertTag, .insertEmbed, .insertMath: break
        default: return false
        }
        if let edit = MarkdownEditing.edit(for: command, in: cellText, selection: cellSelection, indentUnit: "") { applyInCell(edit) }
        return true
    }

    /// Writes the cell's selected text, or the word at its cursor, in a palette colour, as the note's Color menu does.
    func insertColorInCell(hex: String, placeholder: String, paletteHexByName: [String: String]) {
        guard let colored = TextColorEditing.coloring(in: cellText, selection: cellSelection, hex: hex, paletteHexByName: paletteHexByName,
                                                      placeholder: placeholder) else { return }
        applyInCell(colored)
    }
}

extension EditorContextMenuActions {
    #if os(macOS)
    /// These actions for the menu bar's and the toolbar's menus; `firstResponder` is what has the keyboard.
    @MainActor
    func followingEditedTableCell(in blockViews: RenderedBlockViewsOfNote, paletteHexByName: [String: String],
                                  firstResponder: @escaping @MainActor () -> NSResponder? = { NSApp?.keyWindow?.firstResponder }) -> EditorContextMenuActions {
        followingEditedTableCell(editedCell: { [weak blockViews] in
            guard let table = blockViews?.tableCellCommandTarget?.editor, table.editingCell != nil,
                  let text = firstResponder() as? TableCellFieldEditor else { return nil }
            return (text, table)
        }, paletteHexByName: paletteHexByName)
    }
    #else
    /// These actions for the toolbar's and the note menu's Format and Insert.
    @MainActor
    func followingEditedTableCell(in blockViews: RenderedBlockViewsOfNote, paletteHexByName: [String: String]) -> EditorContextMenuActions {
        followingEditedTableCell(editedCell: { [weak blockViews] in blockViews?.editedTableCell }, paletteHexByName: paletteHexByName)
    }
    #endif

    /// These actions for the Format and Insert menus outside the text, which are open to a table's cell too.
    /// The note keeps the cursor it had before the cell was edited, often out of sight, and the menus wrote there: while
    /// one of the note's cells has the keyboard, formatting goes to the cell's text, a command for whole paragraphs does
    /// nothing, and what cannot go in a cell goes below the table.
    @MainActor
    private func followingEditedTableCell(editedCell: @escaping @MainActor () -> (text: TableCellTextEditor, table: LivePreviewTableEditor)?,
                                          paletteHexByName: [String: String]) -> EditorContextMenuActions {
        let noteActions = self
        let leaveCell: @MainActor () -> Void = { editedCell()?.table.leaveTable(.after) }
        func belowTable(_ action: (() -> Void)?) -> (() -> Void)? {
            action.map { action in { leaveCell(); action() } }
        }
        var actions = EditorContextMenuActions(
            run: { command in
                guard let cell = editedCell() else { return noteActions.run(command) }
                cell.text.runInCell(command)
            },
            noteState: noteState,
            apply: { edit in if editedCell() == nil { noteActions.apply(edit) } },
            insertBlock: { block in
                leaveCell()
                noteActions.insertBlock(block)
            },
            colors: colors,
            insertColor: { hex, placeholder in
                guard let cell = editedCell() else { return noteActions.insertColor(hex, placeholder) }
                cell.text.insertColorInCell(hex: hex, placeholder: placeholder, paletteHexByName: paletteHexByName)
            },
            linkToNote: {
                leaveCell()
                noteActions.linkToNote()
            },
            template: belowTable(template),
            offersBase: offersBase, addToFavorites: addToFavorites, addIcon: addIcon, addCover: addCover)
        actions.leaveEditedTableCell = leaveCell
        if let pickOtherColor {
            actions.pickOtherColor = {
                guard let cell = editedCell() else { return pickOtherColor() }
                cell.text.pickOtherColor(paletteHexByName: paletteHexByName)
            }
        }
        actions.chooseBaseEmbed = belowTable(chooseBaseEmbed)
        return actions
    }
}
