/**
 * File: NoteFoldingLineEdit.swift
 * -------------------------------
 * Layer: Core
 * Description: Typing inside one line of a note that leaves the line what it is to folding, told from that line alone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import Foundation

extension NoteFolding {
    /// An edit inside one line that stays what it is to folding: it moves regions, and can change the line's own key.
    struct LineEdit {
        /// What the edit replaced, and the length of what it put there, without the characters it left as they were.
        let replacedRange: NSRange
        let insertedLength: Int
        let lineBefore: String
        let lineAfter: String
        let structure: LineStructure

        /// The line's key without its count, before and after the edit; nil for a line with no key.
        var keyBases: (before: String, after: String)? {
            guard let before = structure.keyBase(ofLine: lineBefore), let after = structure.keyBase(ofLine: lineAfter) else { return nil }
            return (before, after)
        }
    }

    /// Nil for an edit after which the regions must be found again. Reads the edited line and the next one, not the note.
    static func lineEdit(across editedRange: NSRange, replacementLength: Int, before: NSString, after: NSString) -> LineEdit? {
        guard NSMaxRange(editedRange) <= before.length, editedRange.location + replacementLength <= after.length else { return nil }
        let (replacedRange, insertedLength) = narrowed(editedRange, replacementLength: replacementLength, before: before, after: after)
        let insertedRange = NSRange(location: replacedRange.location, length: insertedLength)
        guard before.substring(with: replacedRange).rangeOfCharacter(from: .newlines) == nil,
              after.substring(with: insertedRange).rangeOfCharacter(from: .newlines) == nil else { return nil }
        func lineText(_ text: NSString, containing range: NSRange) -> String {
            var start = 0, contentsEnd = 0
            text.getLineStart(&start, end: nil, contentsEnd: &contentsEnd, for: range)
            return text.substring(with: NSRange(location: start, length: contentsEnd - start))
        }
        let lineBefore = lineText(before, containing: replacedRange), lineAfter = lineText(after, containing: insertedRange)
        guard let lineStructure = structure(of: lineBefore), lineStructure == structure(of: lineAfter),
              indentWidth(of: lineBefore) == indentWidth(of: lineAfter) else { return nil }
        // A list item can open a code fence on its own line (```` - ``` ````), and where its text starts says how far a fence
        // below may be indented: either changes which lines after it are code (HUNT-912).
        if lineStructure == .listItem {
            guard MarkdownFenceSyntax.openingAfterListMarker(lineBefore) == nil, MarkdownFenceSyntax.openingAfterListMarker(lineAfter) == nil,
                  ListItemContainers.LineStart(of: lineBefore).listItemContentColumn == ListItemContainers.LineStart(of: lineAfter).listItemContentColumn
            else { return nil }
        }
        // A `$$` that opens or closes a formula changes which lines after it are text.
        guard ![lineBefore, lineAfter].contains(where: { line in
            ASCIIMarkerSearch.contains("$$", inLine: line) && (DisplayMathLines.closesOpenBlock(line) || DisplayMathLines.opensBlockAtLineStart(line))
        }) else { return nil }
        // A line that underlines the one above it (`===`), or is underlined by the one below,
        // is part of a setext heading, so editing it can change a region or its key.
        func nextLineText(_ text: NSString, after range: NSRange) -> String? {
            var lineEnd = 0
            text.getLineStart(nil, end: &lineEnd, contentsEnd: nil, for: range)
            guard lineEnd < text.length else { return nil }
            return lineText(text, containing: NSRange(location: lineEnd, length: 0))
        }
        guard MarkdownHeadingSyntax.setextUnderlineLevel(lineBefore) == nil, MarkdownHeadingSyntax.setextUnderlineLevel(lineAfter) == nil,
              nextLineText(before, after: replacedRange).flatMap(MarkdownHeadingSyntax.setextUnderlineLevel) == nil,
              nextLineText(after, after: insertedRange).flatMap(MarkdownHeadingSyntax.setextUnderlineLevel) == nil else { return nil }
        return LineEdit(replacedRange: replacedRange, insertedLength: insertedLength, lineBefore: lineBefore, lineAfter: lineAfter, structure: lineStructure)
    }

    /// Whether an edit surely leaves the lines of `foldedKeys` the keys they have: typed in a line that stays what it is, and
    /// whose text, before and after, is none that they count.
    static func keepsKeys(_ foldedKeys: Set<String>, across editedRange: NSRange, replacementLength: Int, before: NSString, after: NSString) -> Bool {
        guard let edit = lineEdit(across: editedRange, replacementLength: replacementLength, before: before, after: after) else { return false }
        guard let keyBases = edit.keyBases else { return true }
        return !foldedKeys.contains { key in hasKey(key, withBase: keyBases.before) || hasKey(key, withBase: keyBases.after) }
    }

    /// An edit without the characters it left as they were. The text storage can report more than the typing changed (a whole
    /// line restyled with the character typed); only the characters that differ count.
    private static func narrowed(_ editedRange: NSRange, replacementLength: Int, before: NSString,
                                 after: NSString) -> (replacedRange: NSRange, insertedLength: Int) {
        var replacedRange = editedRange, insertedLength = replacementLength
        while replacedRange.length > 0, insertedLength > 0,
              before.character(at: replacedRange.location) == after.character(at: replacedRange.location) {
            replacedRange.location += 1; replacedRange.length -= 1; insertedLength -= 1
        }
        while replacedRange.length > 0, insertedLength > 0,
              before.character(at: NSMaxRange(replacedRange) - 1) == after.character(at: replacedRange.location + insertedLength - 1) {
            replacedRange.length -= 1; insertedLength -= 1
        }
        return (replacedRange, insertedLength)
    }
}
