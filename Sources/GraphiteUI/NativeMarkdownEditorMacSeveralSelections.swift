/**
 * File: NativeMarkdownEditorMacSeveralSelections.swift
 * ----------------------------------------------------
 * Layer: UI
 * Description: Bold, colours, links, headings, lists, indentation and moved lines on a selection of several pieces on the Mac: every piece takes it.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 31/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// Runs `command` on each piece of a selection made with the Command key, as one step of Undo, and leaves the pieces
    /// selected. False for a selection of one piece and for commands that act at the cursor.
    func runOnEachSelection(_ command: EditorCommand, in textView: NSTextView) -> Bool {
        let selections = textView.selectedRanges.map(\.rangeValue)
        let behavior = configuration.editingBehavior
        guard selections.count > 1, !(movesLines(command) && !session.foldedKeys.isEmpty),
              let (edits, selectionsAfter) = SelectedPiecesEditing.edits(for: command, on: selections, in: currentSource(of: textView),
                                                                         indentUnit: behavior.indentUnit, tabSize: behavior.tabSize) else { return false }
        return make(edits, selecting: selectionsAfter, in: textView)
    }

    /// A folded section moves as one unit, which only the lines of one selection do.
    private func movesLines(_ command: EditorCommand) -> Bool {
        if case .moveLinesUp = command { return true }
        if case .moveLinesDown = command { return true }
        return false
    }

    /// Makes `edits`, all on the text as it is and in its order, as one step of Undo. Always true: nothing is left to do.
    func make(_ edits: [MarkdownTextEdit], selecting selectionsAfter: [NSRange], in textView: NSTextView) -> Bool {
        guard let textStorage = textView.textStorage else { return true }
        let edits = edits.filter { edit in edit.changesText(textStorage.mutableString) }
        guard let first = edits.first, let last = edits.last,
              !edits.contains(where: { edit in cutsIntoConcealedProperties(edit.range, in: textView) }) else { return true }
        isMakingCommandEdit = true
        defer { isMakingCommandEdit = false }
        MacEditorUndoSelection.recording(in: textView, undoManager: noteUndoManager, editedRange: NSUnionRange(first.range, last.range)) {
            for edit in edits.reversed() where textView.shouldChangeText(in: edit.range, replacementString: edit.replacement) {
                textStorage.replaceCharacters(in: edit.range, with: edit.replacement)
                textView.didChangeText()
            }
            if selectionsAfter.allSatisfy({ range in NSMaxRange(range) <= textStorage.length }) {
                textView.selectedRanges = selectionsAfter.map { range in NSValue(range: range) }
            }
            return true
        }
        return true
    }

    /// Lets the menus and the command palette, which know one selection of the note, run a command on all of its pieces.
    func offerCommandsOnEachSelection(of textView: NSTextView) {
        session.runOnEachSelection = { [weak self, weak textView] command in
            guard let self, let textView else { return false }
            return self.runBetweenPictures(command, in: textView) || self.runOnEachSelection(command, in: textView)
        }
    }
}

/// The edits of a command on several pieces of a note's text.
enum SelectedPiecesEditing {
    /// The edits in the note's order, all on the text as it is, and what is selected after them; nil for a command that acts
    /// at the cursor. `selections` are in the note's order and do not overlap, as a text view keeps them.
    static func edits(for command: EditorCommand, on selections: [NSRange], in text: NSString, indentUnit: String,
                      tabSize: Int) -> (edits: [MarkdownTextEdit], selectionsAfter: [NSRange])? {
        func edit(_ selection: NSRange, _ text: NSString) -> MarkdownTextEdit? {
            MarkdownEditing.edit(for: command, in: text, selection: selection, indentUnit: indentUnit, tabSize: tabSize)
        }
        switch command {
        case .wrap, .textColor, .highlightColor:
            return edits(markingUpEachOf: selections, with: { selection in edit(selection, text) }, removes: { edit in removesMarkup(edit, of: command) })
        case .insertWikilink, .insertMarkdownLink, .insertTag, .insertEmbed:
            return edits(linkingEachOf: selections, in: text, with: { selection in edit(selection, text) })
        case .numberedList: return edits(changingLinesOf: selections, in: text, numbersLines: true, with: edit)
        case .heading, .bulletList, .quote: return edits(changingLinesOf: selections, in: text, numbersLines: false, with: edit)
        case .task:
            // The lines are told apart by their number, which a repeating task's next occurrence changes: it is added afterwards.
            let ticked = edits(changingLinesOf: selections, in: text, numbersLines: false) { selection, lines in
                MarkdownEditing.togglingTask(in: lines, selection: selection)
            }
            return addingNextOccurrences(to: ticked.edits, selecting: ticked.selectionsAfter, in: text)
        case .indent, .outdent:
            var outdents = false
            if case .outdent = command { outdents = true }
            let changed = MarkdownEditing.changingIndentation(ofEach: selections, outdents: outdents, in: text, indentUnit: indentUnit, tabSize: tabSize)
            return ([changed.edit], changed.selectionsAfter)
        case .moveLinesUp: return MarkdownEditing.movingLines(up: true, ofEach: selections, in: text).map { moved in ([moved.edit], moved.selectionsAfter) }
        case .moveLinesDown: return MarkdownEditing.movingLines(up: false, ofEach: selections, in: text).map { moved in ([moved.edit], moved.selectionsAfter) }
        case .undo, .redo, .lineBreakInItem, .insertTable, .insertBase, .attach, .draw, .find,
             .findAndReplace, .dismissKeyboard, .followLink, .tableCell, .removeLink, .insertCodeBlock, .insertCallout, .insertMathBlock,
             .insertEmbedBlock, .insertFootnote, .toggleFold, .deleteBlock, .deleteSelection, .key, .insertMath, .mathSnippet:
            return nil
        }
    }

    // MARK: Inline markup

    /// Whether the edit takes the markup off its piece. Another colour can be written shorter than the one it replaces.
    private static func removesMarkup(_ edit: MarkdownTextEdit, of command: EditorCommand) -> Bool {
        if case .highlightColor = command { return !edit.replacement.contains("==") }
        if case .textColor(let hex, _) = command { return hex == nil }
        return growth(edit) < 0
    }

    private static func growth(_ edit: MarkdownTextEdit) -> Int { edit.replacement.utf16.count - edit.range.length }

    /// When a piece takes the markup, one that has it keeps it: only when all have it is it taken off.
    private static func edits(markingUpEachOf selections: [NSRange], with makeEdit: (NSRange) -> MarkdownTextEdit?,
                              removes: (MarkdownTextEdit) -> Bool) -> (edits: [MarkdownTextEdit], selectionsAfter: [NSRange]) {
        let pieces = selections.map { selection in (selection: selection, edit: makeEdit(selection)) }
        let addsMarkup = pieces.contains { piece in
            guard let edit = piece.edit else { return false }
            return !removes(edit) && !(edit.range.length == 0 && edit.replacement.isEmpty)
        }
        var edits: [MarkdownTextEdit] = [], selectionsAfter: [NSRange] = [], shift = 0
        for piece in pieces {
            let endOfLastEdit = edits.last.map { last in NSMaxRange(last.range) } ?? 0
            guard let edit = piece.edit, !addsMarkup || !removes(edit), edit.range.location >= endOfLastEdit else {
                selectionsAfter.append(NSRange(location: piece.selection.location + shift, length: piece.selection.length))
                continue
            }
            edits.append(edit)
            selectionsAfter.append(NSRange(location: edit.selectionAfter.location + shift, length: edit.selectionAfter.length))
            shift += growth(edit)
        }
        return (edits, selectionsAfter)
    }

    // MARK: Links

    /// Each piece's words as a link, a tag or an embed, the words still selected.
    static func edits(linkingEachOf selections: [NSRange], in text: NSString,
                              with makeEdit: (NSRange) -> MarkdownTextEdit?) -> (edits: [MarkdownTextEdit], selectionsAfter: [NSRange]) {
        var edits: [MarkdownTextEdit] = [], selectionsAfter: [NSRange] = [], shift = 0
        for selection in selections where selection.length > 0 {
            guard let edit = makeEdit(selection) else { continue }
            let words = (edit.replacement as NSString).range(of: text.substring(with: selection), options: .literal)
            edits.append(edit)
            // Brackets in the words are written with a backslash: then the whole link is selected.
            let selectedPart = words.location == NSNotFound ? NSRange(location: 0, length: edit.replacement.utf16.count) : words
            selectionsAfter.append(NSRange(location: edit.range.location + shift + selectedPart.location, length: selectedPart.length))
            shift += growth(edit)
        }
        return (edits, selectionsAfter)
    }

    // MARK: Lines

    /// The lines of all pieces changed as if they stood together, so they are made headings, items or quotes unless every one
    /// is; apart from their numbers, which start again where other text stands between them.
    private static func edits(changingLinesOf selections: [NSRange], in text: NSString, numbersLines: Bool,
                              with makeEdit: (NSRange, NSString) -> MarkdownTextEdit?) -> (edits: [MarkdownTextEdit], selectionsAfter: [NSRange]) {
        var groups: [NSRange] = []
        for selection in selections {
            // A piece that ends with a line break does not reach into the next line.
            let endsWithLineBreak = text.substring(with: selection).last?.isNewline == true
            let lines = text.lineRange(for: endsWithLineBreak ? NSRange(location: selection.location, length: selection.length - 1) : selection)
            if let last = groups.last, lines.location <= NSMaxRange(last) {
                groups[groups.count - 1] = NSUnionRange(last, lines)
            } else {
                groups.append(lines)
            }
        }
        func changed(_ lines: String) -> String {
            let linesText = lines as NSString
            guard let edit = makeEdit(NSRange(location: 0, length: linesText.length), linesText) else { return lines }
            return linesText.replacingCharacters(in: edit.range, with: edit.replacement)
        }
        let groupTexts = groups.map { group in text.substring(with: group) }
        var changedLines = wholeLines(of: changed(groupTexts.joined()))[...]
        var edits: [MarkdownTextEdit] = []
        for (group, groupText) in zip(groups, groupTexts) {
            let lineCount = wholeLines(of: groupText).count
            var replacement = changedLines.prefix(lineCount).joined()
            changedLines = changedLines.dropFirst(lineCount)
            if numbersLines, isNumbered(replacement) {
                let ownNumbers = changed(groupText)
                // Numbered before: its own change would take the numbers off.
                replacement = isNumbered(ownNumbers) ? ownNumbers : groupText
            }
            if replacement != groupText { edits.append(MarkdownTextEdit(range: group, replacement: replacement, selectionAfter: group)) }
        }
        return (edits, selections.map { selection in
            let start = place(selection.location, after: edits, in: text), end = place(NSMaxRange(selection), after: edits, in: text)
            return NSRange(location: start, length: max(end - start, 0))
        })
    }

    /// `edits` with the next occurrence of each repeating task they tick on a line above it, past which the selections move.
    private static func addingNextOccurrences(to edits: [MarkdownTextEdit], selecting selections: [NSRange],
                                              in text: NSString) -> (edits: [MarkdownTextEdit], selectionsAfter: [NSRange]) {
        var insertions: [(location: Int, length: Int)] = [], shift = 0
        let widenedEdits = edits.map { edit in
            let widened = edit.addingNextOccurrences(in: text)
            defer { shift += growth(edit) }
            guard growth(widened) != growth(edit) else { return widened }
            var tickedLines = wholeLines(of: edit.replacement)[...], location = edit.range.location + shift
            for line in wholeLines(of: widened.replacement) {
                if line == tickedLines.first {
                    location += line.utf16.count
                    tickedLines.removeFirst()
                } else {
                    insertions.append((location, line.utf16.count))
                }
            }
            return widened
        }
        func moved(_ location: Int) -> Int {
            insertions.filter { insertion in insertion.location <= location }.reduce(location) { sum, insertion in sum + insertion.length }
        }
        return (widenedEdits, selections.map { selection in
            let start = moved(selection.location)
            return NSRange(location: start, length: moved(NSMaxRange(selection)) - start)
        })
    }

    private static func isNumbered(_ lines: String) -> Bool {
        wholeLines(of: lines).contains { line in MarkdownListSyntax.listLine(line)?.orderedNumber != nil }
    }

    /// The lines of `lines`, each with its line break.
    private static func wholeLines(of lines: String) -> [String] {
        let text = lines as NSString
        var wholeLines: [String] = [], location = 0
        while location < text.length {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            wholeLines.append(text.substring(with: line))
            location = NSMaxRange(line)
        }
        return wholeLines
    }

    /// Where a place in the text goes: the changes are at the lines' starts, so it stays as far from its line's end, and a
    /// line's start stays its start.
    private static func place(_ location: Int, after edits: [MarkdownTextEdit], in text: NSString) -> Int {
        var shift = 0
        for edit in edits {
            if location >= NSMaxRange(edit.range), location > edit.range.location { shift += growth(edit); continue }
            guard location >= edit.range.location else { break }
            let after = edit.replacement as NSString
            var lineStart = edit.range.location, changedLineStart = 0
            while true {
                let line = text.lineRange(for: NSRange(location: lineStart, length: 0))
                let changedLine = after.lineRange(for: NSRange(location: changedLineStart, length: 0))
                if location < NSMaxRange(line) || NSMaxRange(changedLine) == after.length {
                    let placeInLine = location == line.location ? changedLine.location : NSMaxRange(changedLine) - (NSMaxRange(line) - location)
                    return edit.range.location + shift + max(changedLine.location, placeInLine)
                }
                lineStart = NSMaxRange(line)
                changedLineStart = NSMaxRange(changedLine)
            }
        }
        return location + shift
    }
}
#endif
