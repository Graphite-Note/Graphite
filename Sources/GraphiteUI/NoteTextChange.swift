/**
 * File: NoteTextChange.swift
 * --------------------------
 * Layer: UI
 * Description: A change of a note's text that Undo can take back, the changes of one step made in another place of the note,
 *              and what moves with a text changed without the editor.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation
import GraphiteCore

struct NoteTextChange {
    /// Where the text was changed, in the text before it.
    let range: NSRange
    let replacedText: String
    var replacement: String

    var reversed: NoteTextChange {
        NoteTextChange(range: NSRange(location: range.location, length: replacement.utf16.count), replacedText: replacement, replacement: replacedText)
    }
}

/// The changes of one step made in another place of the note, which Undo takes back here from the last to the first.
@MainActor
final class EditsMadeElsewhere {
    private(set) var changes: [NoteTextChange]

    init(_ changes: [NoteTextChange]) { self.changes = changes }

    var reversed: EditsMadeElsewhere { EditsMadeElsewhere(changes.reversed().map(\.reversed)) }

    /// Adds the next change of the same step; letters typed one after another are one change.
    func append(_ change: NoteTextChange) {
        if let last = changes.last, change.range == NSRange(location: last.range.location + last.replacement.utf16.count, length: 0) {
            changes[changes.count - 1].replacement += change.replacement
        } else {
            changes.append(change)
        }
    }
}

extension MarkdownSession {
    /// An editor moves its cursor and its place past the change as it applies it. Without one, as in reading view or behind
    /// another tab, they are moved here: a quote or a recording put in at the cursor went into the middle of other words.
    func takeTextMadeElsewhere(_ newText: String) {
        let textBefore = text as NSString
        text = newText
        guard !isEditorAttached, NSMaxRange(selection) > 0 || savedScrollLocation != nil || !foldedKeys.isEmpty,
              let change = TextDifference.changedRanges(from: textBefore, to: newText as NSString) else { return }
        func moved(_ range: NSRange) -> NSRange { TextDifference.selection(range, from: textBefore, to: newText as NSString, changedAt: change) }
        if NSMaxRange(selection) > 0 { selection = moved(selection) }
        savedScrollLocation = savedScrollLocation.map { location in moved(NSRange(location: location, length: 0)).location }
        foldedKeys = NoteFolding.foldedKeys(foldedKeys, following: textBefore as String, to: newText,
                                            replacing: change.replacedRange, with: change.replacementRange)
    }
}
