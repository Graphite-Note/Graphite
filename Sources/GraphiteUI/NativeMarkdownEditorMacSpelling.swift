/**
 * File: NativeMarkdownEditorMacSpelling.swift
 * -------------------------------------------
 * Layer: UI
 * Description: Which words of a note the Mac's spelling checker marks, and where the substitutions chosen in the Edit menu
 *              leave the text as typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteCore

extension NativeMarkdownEditor.Coordinator {
    /// The spelling checker marks nothing in a block's concealed source, nor in hidden inline markup such as a
    /// span's `style` or a colour's hex: its marks were drawn at the hidden text's size, a red speck in the text or
    /// above the block's view. Code, formulas, addresses and tags are not checked either, as in Obsidian.
    func textView(_ textView: NSTextView, shouldSetSpellingState value: Int, range affectedCharRange: NSRange) -> Int {
        guard value != 0 else { return value }
        let inConcealedBlock = concealedEntries(in: textView).contains { entry in NSIntersectionRange(entry.range, affectedCharRange).length > 0 }
        let inHiddenMarkup = textView.textStorage.map { storage in MarkdownTextStyler.touchesConcealedMarkup(affectedCharRange, in: storage) } ?? false
        guard !inConcealedBlock, !inHiddenMarkup else { return 0 }
        let isSkipped = styling.rangesWithoutSpelling(onLinesTouching: affectedCharRange, in: textView, source: currentSource(of: textView))
            .contains { range in NSIntersectionRange(range, affectedCharRange) == affectedCharRange }
        return isSkipped ? 0 : value
    }

    /// Words are marked while they are typed, before the closing backtick or dollar sign makes them code or a formula, and
    /// AppKit keeps those marks: they are taken off the line being written at its next check.
    func textView(_ textView: NSTextView, didCheckTextIn range: NSRange, types checkingTypes: NSTextCheckingTypes,
                  options: [NSSpellChecker.OptionKey: Any], results: [NSTextCheckingResult], orthography: NSOrthography,
                  wordCount: Int) -> [NSTextCheckingResult] {
        let source = currentSource(of: textView)
        let cursor = NSRange(location: min(textView.selectedRange().location, source.length), length: 0)
        for skippedRange in styling.rangesWithoutSpelling(onLinesTouching: cursor, in: textView, source: source)
        where NSIntersectionRange(skippedRange, range).length > 0 {
            textView.setSpellingState(0, range: skippedRange)
        }
        return results.filter { result in
            // A result's range counts from the start of the checked text.
            let resultRange = NSRange(location: range.location + result.range.location, length: result.range.length)
            return result.replacementString == nil || takesSubstitution(resultRange, in: textView, source: source)
        }
    }

    /// Whether Smart Quotes, Smart Dashes, a text replacement or a corrected word may change `range`. Not in code, a formula,
    /// an address, a wikilink, an HTML tag or comment, or the properties, where `“` and `—` are other characters than the
    /// ones meant, nor in a line made of dashes: a rule, the lines around the properties and the line under a table's header.
    private func takesSubstitution(_ range: NSRange, in textView: NSTextView, source: NSString) -> Bool {
        guard NSMaxRange(range) <= source.length else { return true }
        let lineRange = source.lineRange(for: range)
        if source.substring(with: lineRange).allSatisfy({ character in "-|: >".contains(character) || character.isNewline }) { return false }
        // An odd backtick before it opened code whose closing one is still to be typed.
        let textBefore = source.substring(with: NSRange(location: lineRange.location, length: range.location - lineRange.location))
        guard textBefore.count(where: { character in character == "`" }).isMultiple(of: 2) else { return false }
        if let linkOpening = textBefore.range(of: "[[", options: .backwards), !textBefore[linkOpening.upperBound...].contains("]]") { return false }
        if let targetOpening = textBefore.range(of: "](", options: .backwards), !textBefore[targetOpening.upperBound...].contains(")") { return false }
        // An HTML tag, whose quotes hold its values, or a comment, whose dashes end it.
        if let tagOpening = textBefore.lastIndex(of: "<"), let afterOpening = textBefore[tagOpening...].dropFirst().first,
           afterOpening.isLetter || "/!".contains(afterOpening), !textBefore[tagOpening...].contains(">") { return false }
        return !styling.rangesWithoutSpelling(onLinesTouching: range, in: textView, source: source)
            .contains { skippedRange in NSIntersectionRange(skippedRange, range).length > 0 }
    }
}
#endif
