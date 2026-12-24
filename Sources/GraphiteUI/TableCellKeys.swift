/**
 * File: TableCellKeys.swift
 * -------------------------
 * Layer: UI
 * Description: What a Live Preview table's cell field tells its table: keys, where the caret goes, and copying and pasting cells.
 *
 * Authors: Bahey Shalash
 * Version: 0.5
 * Date: 23/12/2026
 */

import Foundation
import CoreGraphics

/// A way out of a cell, in the table's reading order: backward is the cell before, forward the
/// cell after. The field turns the arrow keys into these for the text's own direction.
enum TableCellDirection: Equatable {
    case up, down, backward, forward
}

/// A key a table cell's editor gives the table, as Obsidian's cell editor does.
enum TableCellKey: Equatable {
    case returnKey, tab, backtab, escape
    /// An arrow pressed at the cell's edge: its first or last line, its start or end.
    case leave(TableCellDirection)
    /// Shift with an arrow at the cell's edge, or while cells are selected.
    case extendSelection(TableCellDirection)
    /// Backspace or Delete while cells are selected.
    case deleteSelection
    /// ⌘Z and ⇧⌘Z, which undo the note's own history.
    case undo, redo
}

/// Where the caret goes in a cell the editor opens.
enum TableCellCaret: Equatable {
    case end, start, all
    /// The start of the cell's last line, where Up from the cell below lands.
    case lastLineStart
    /// Nearest this point of the field, as where a click was.
    case point(CGPoint)
}

/// What was last selected in the edited cell's field. The table's view can be made again while the cell is edited, as when
/// the table moves into its scroll view: the new field took the keyboard with the caret where the cell was opened,
/// after Tab with all of its text selected, and the next letter replaced what had been typed.
@MainActor final class TableCellKeptSelection {
    /// Nil until the field has the keyboard after its cell was opened.
    var range: NSRange? {
        didSet { if let rangePlacedByKey, range != rangePlacedByKey { hasMovedSinceKey = true } }
    }
    /// Where the key that opened the cell put the caret at once, nil for a cell opened otherwise.
    private var rangePlacedByKey: NSRange?
    /// Whether a cell was opened and no key has put its caret yet. `range` does not tell: the Mac's field reports a selection
    /// as soon as it is given the new cell's text, before the caret is placed.
    private var awaitsCaretOfKey = false
    #if os(macOS)
    /// The field made last for the edited cell. One made before it no longer speaks for the cell: its editing ends as the
    /// table's view is made again, which does not close the cell.
    weak var field: TableCellMacTextField?
    #endif

    nonisolated init() {}

    /// Another cell is opened, or the same one anew: nothing is selected in it yet.
    func cellWasOpened() {
        range = nil
        rangePlacedByKey = nil
        awaitsCaretOfKey = true
        hasMovedSinceKey = false
    }

    /// Runs `placement`, which puts the caret where a key that the table answered wants it.
    func placingCaretForKey(_ placement: () -> NSRange) {
        let placedRange = placement()
        if awaitsCaretOfKey { rangePlacedByKey = placedRange }
        awaitsCaretOfKey = false
    }

    /// Whether the cell was typed in, or its caret moved, since the key that opened it: the view's update for that key comes
    /// later, and putting the caret there again selected the typed letters, which the next one replaced. A caret that came
    /// back to where the key put it, as after a letter and Left, has moved too.
    private(set) var hasMovedSinceKey = false
}

/// What the cell's field asks of its table besides keys: whether cells are selected (the
/// field then types nothing and the arrows move the selection), and copying and pasting them.
struct TableCellFieldActions {
    var hasCellSelection: () -> Bool = { false }
    /// Copies the selected cells, and with `cut` deletes them; false when none are selected.
    var copyCells: (_ cut: Bool) -> Bool = { _ in false }
    /// Pastes copied cells or a Markdown table into the table; false for other text.
    var pasteCells: () -> Bool = { false }
    /// Selects every cell of the table, for a fourth click on the edited cell.
    var selectAllCells: () -> Void = {}
}

/// The caret's place in a cell's text for a `TableCellCaret`, in UTF-16 offsets.
enum TableCellCaretRange {
    /// A kept selection (`TableCellKeptSelection`), inside the text as it is now.
    static func range(ofKept selection: NSRange, in text: String) -> NSRange {
        let length = (text as NSString).length
        let start = min(selection.location, length)
        return NSRange(location: start, length: min(NSMaxRange(selection), length) - start)
    }

    /// A kept selection (`TableCellKeptSelection`) of `formerText`, in the cell's text after a change made in the note.
    static func range(ofKept selection: NSRange, from formerText: String, to text: String) -> NSRange {
        let formerText = formerText as NSString
        let keptSelection = range(ofKept: selection, in: formerText as String)
        // All of the cell was selected, as after Tab, and nothing typed: all of it still is.
        if formerText.length > 0, keptSelection.length == formerText.length { return NSRange(location: 0, length: (text as NSString).length) }
        guard let change = TextDifference.changedRanges(from: formerText, to: text as NSString) else { return keptSelection }
        return TextDifference.selection(keptSelection, from: formerText, to: text as NSString, changedAt: change)
    }

    static func range(for caret: TableCellCaret, in text: String, pointIndex: (CGPoint) -> Int?) -> NSRange {
        let length = (text as NSString).length
        switch caret {
        case .end: return NSRange(location: length, length: 0)
        case .start: return NSRange(location: 0, length: 0)
        case .all: return NSRange(location: 0, length: length)
        case .lastLineStart:
            let lastBreak = (text as NSString).rangeOfCharacter(from: .newlines, options: .backwards)
            return NSRange(location: lastBreak.location == NSNotFound ? 0 : NSMaxRange(lastBreak), length: 0)
        case .point(let point):
            return NSRange(location: min(max(pointIndex(point) ?? length, 0), length), length: 0)
        }
    }
}
