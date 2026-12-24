/**
 * File: NewTableCellEditing.swift
 * -------------------------------
 * Layer: UI
 * Description: A table inserted on the phone in Live Preview shows as its grid at once, its first cell being edited
 *              with its row and column controls, instead of as Markdown until the cursor leaves it.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#endif

/// The table a phone just inserted in Live Preview, which the table's view edits once it shows.
/// Live Preview shows a block's Markdown while the cursor is in it, so a table inserted with its
/// first word selected showed as `| Column | Column |` lines; the insertion now leaves the cursor
/// below the table and leaves its first cell to the table's own editor, which shows the grid's
/// controls while a cell is edited. Kept by the note's session, read by its table views.
@MainActor
final class NewTableCellEditing {
    /// Where the table starts in the note, as the insertion left it.
    private var pendingTableStart: Int?
    /// How many views of the table may still take the request. The table's first view can be replaced by another a
    /// moment later, as when the note leaves the reading view for the editor, and the field of the replaced one loses the
    /// keyboard: the next view takes the request again.
    private var remainingTakes = 0
    static let maximumTakes = 2
    /// Set by the editor: scrolls the note so the line below the new table shows. The keyboard its first cell raises
    /// covers the table otherwise, as nothing else moves a note for a field inside it. Given where the keyboard will be
    /// on the screen while it still rises, nil once it is up and the note's view ends above it.
    var revealTable: ((_ risingKeyboardFrame: CGRect?) -> Void)?
    #if canImport(UIKit)
    private var keyboardObservers: [NSObjectProtocol] = []
    #endif

    /// Asks the view of the table starting at `location` to edit its first cell.
    func request(tableStartingAt location: Int) {
        pendingTableStart = location
        remainingTakes = Self.maximumTakes
    }

    /// Whether the table starting at `location` was just inserted, so its view edits its first cell. A request is
    /// answered at most `maximumTakes` times, and forgotten once the keyboard goes: a table drawn again later is not edited.
    func takeRequest(forTableStartingAt location: Int?) -> Bool {
        guard let location, location == pendingTableStart, remainingTakes > 0 else { return false }
        remainingTakes -= 1
        if remainingTakes == 0 { pendingTableStart = nil }
        followTheKeyboard()
        return true
    }

    /// Forgets the request: the person left the table, or it was answered.
    func forgetRequest() {
        pendingTableStart = nil
        remainingTakes = 0
        #if canImport(UIKit)
        for observer in keyboardObservers { NotificationCenter.default.removeObserver(observer) }
        keyboardObservers = []
        #endif
    }

    /// As the keyboard comes up for the cell the table moves above it, and again once it is up, for a note whose view was
    /// still being given its smaller size; once the keyboard goes the request is over.
    private func followTheKeyboard() {
        #if canImport(UIKit)
        guard keyboardObservers.isEmpty else { return }
        let center = NotificationCenter.default
        keyboardObservers = [
            center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] notification in
                let keyboardFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                Task { @MainActor in if let keyboardFrame { self?.revealTable?(keyboardFrame) } }
            },
            center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.revealTable?(nil) }
            },
            center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.forgetRequest() }
            },
        ]
        #endif
    }

    /// `edit` as the phone makes it in Live Preview (`mode`), when it inserts a table: the cursor
    /// below the table (`insertionLeavingTheGrid`) and the table's view asked to edit its first
    /// cell. Any other edit, in another mode or on another device, stays as it is.
    func gridInsertion(_ edit: MarkdownTextEdit, in source: NSString, mode: NoteViewMode) -> MarkdownTextEdit {
        guard mode == .livePreview, SettingsDevice.current == .phone, let gridInsertion = Self.insertionLeavingTheGrid(edit, in: source) else { return edit }
        request(tableStartingAt: gridInsertion.tableStart)
        return gridInsertion.edit
    }

    /// A table insertion into `source` with the cursor at the start of the line after the table
    /// instead of on its first word, and where the table starts; nil for an edit that inserts no
    /// table. A table that would end the note gets a line break after it, for the cursor to go to.
    nonisolated static func insertionLeavingTheGrid(_ edit: MarkdownTextEdit, in source: NSString) -> (edit: MarkdownTextEdit, tableStart: Int)? {
        var replacement = edit.replacement
        let lineBreak = NoteLineBreaks.lineBreak(in: source as String)
        let block = NoteLineBreaks.rewriting(EditorContextMenuContent.tableBlock, asIn: source as String)
        let blockRange = (replacement as NSString).range(of: block, options: .literal)
        guard blockRange.location != NSNotFound, NSMaxRange(edit.range) <= source.length else { return nil }
        let textAfterBlock = (replacement as NSString).substring(from: NSMaxRange(blockRange))
            + source.substring(from: NSMaxRange(edit.range))
        let lineBreakAfterBlock = textAfterBlock.hasPrefix("\r\n") ? 2 : textAfterBlock.hasPrefix("\n") ? 1 : 0
        if lineBreakAfterBlock == 0 {
            replacement = (replacement as NSString).replacingCharacters(in: NSRange(location: NSMaxRange(blockRange), length: 0), with: lineBreak)
        }
        let cursor = edit.range.location + NSMaxRange(blockRange) + (lineBreakAfterBlock == 0 ? lineBreak.utf16.count : lineBreakAfterBlock)
        let movedEdit = MarkdownTextEdit(range: edit.range, replacement: replacement, selectionAfter: NSRange(location: cursor, length: 0))
        return (movedEdit, edit.range.location + blockRange.location)
    }
}
