/**
 * File: NativeMarkdownEditorMacSpelling.swift
 * -------------------------------------------
 * Layer: UI
 * Description: Which words of a note the Mac's spelling checker marks.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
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
        return results
    }
}
#endif
