/**
 * File: NoteTextChange.swift
 * --------------------------
 * Layer: UI
 * Description: A change of a note's text that Undo can take back, the changes of one step made in another place of the note,
 *              and what moves with a text changed without the editor.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 31/12/2026
 */

import Foundation
import GraphiteCore

struct NoteTextChange: Equatable {
    /// Where the text was changed, in the text before it.
    let range: NSRange
    let replacedText: String
    var replacement: String

    init(range: NSRange, replacedText: String, replacement: String) {
        self.range = range
        self.replacedText = replacedText
        self.replacement = replacement
    }

    /// The smallest change from one text to another; nil for the same text.
    init?(from oldText: NSString, to newText: NSString) {
        guard let ranges = TextDifference.changedRanges(from: oldText, to: newText) else { return nil }
        self.init(range: ranges.replacedRange, replacedText: oldText.substring(with: ranges.replacedRange),
                  replacement: newText.substring(with: ranges.replacementRange))
    }

    var reversed: NoteTextChange {
        NoteTextChange(range: NSRange(location: range.location, length: replacement.utf16.count), replacedText: replacement, replacement: replacedText)
    }

    /// The UTF-16 units it holds.
    var characterCount: Int { replacedText.utf16.count + replacement.utf16.count }

    /// Whether it only adds text or only removes some. An accent typed after its letter adds to it, though both are one character.
    var isInsertionOrDeletion: Bool {
        let isLonger = replacement.utf16.count > replacedText.utf16.count
        let shorter = isLonger ? replacedText : replacement, longer = isLonger ? replacement : replacedText
        return longer.utf16.starts(with: shorter.utf16) || longer.utf16.reversed().starts(with: shorter.utf16.reversed())
    }

    /// Whether the text is the same after it, as after letters typed and deleted again.
    var isWithoutEffect: Bool { (replacedText as NSString).isEqual(to: replacement) }

    /// Where the new text is, in the text after it.
    private var replacementRange: NSRange { NSRange(location: range.location, length: replacement.utf16.count) }

    /// This change and `later`, made in the text after it, as one: the letters of a word are one change. Nil when text neither
    /// of them touched is between them.
    func followed(by later: NoteTextChange) -> NoteTextChange? {
        let written = replacementRange
        if later.range == NSRange(location: NSMaxRange(written), length: 0) {
            return NoteTextChange(range: range, replacedText: replacedText, replacement: replacement + later.replacement)
        }
        guard later.range.location <= NSMaxRange(written), NSMaxRange(later.range) >= written.location else { return nil }
        let keptBefore = max(later.range.location - written.location, 0)
        let keptAfter = max(NSMaxRange(written) - NSMaxRange(later.range), 0)
        // What `later` replaced on either side of the text written here was there before both.
        let removedBefore = max(written.location - later.range.location, 0)
        let removedAfter = max(NSMaxRange(later.range) - NSMaxRange(written), 0)
        let writtenText = replacement as NSString, removedText = later.replacedText as NSString
        let oldText = removedText.substring(to: removedBefore) + replacedText + removedText.substring(from: removedText.length - removedAfter)
        let newText = writtenText.substring(to: keptBefore) + later.replacement + writtenText.substring(from: writtenText.length - keptAfter)
        return NoteTextChange(range: NSRange(location: range.location - removedBefore, length: oldText.utf16.count), replacedText: oldText, replacement: newText)
    }

    /// `text` with `changes` made in it one after another; nil when one of them is not a change of that text.
    static func text(after changes: [NoteTextChange], in text: String) -> String? {
        let result = NSMutableString(string: text)
        for change in changes {
            guard NSMaxRange(change.range) <= result.length, (result.substring(with: change.range) as NSString).isEqual(to: change.replacedText) else { return nil }
            result.replaceCharacters(in: change.range, with: change.replacement)
        }
        return result as String
    }

    /// Where `changes`, made one after another, replace text of the text before all of them.
    static func rangesReplaced(by changes: [NoteTextChange]) -> [NSRange] {
        var earlierChanges: [NoteTextChange] = []
        return changes.map { change in
            var start = change.range.location, end = NSMaxRange(change.range)
            for earlier in earlierChanges.reversed() {
                let written = earlier.replacementRange, lengthChange = written.length - earlier.range.length
                if start >= NSMaxRange(written) { start -= lengthChange } else if start > written.location { start = earlier.range.location }
                if end >= NSMaxRange(written) { end -= lengthChange } else if end > written.location { end = NSMaxRange(earlier.range) }
            }
            earlierChanges.append(change)
            return NSRange(location: start, length: max(end - start, 0))
        }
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
