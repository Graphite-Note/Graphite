/**
 * File: NoteAccessibilityRotors.swift
 * -----------------------------------
 * Layer: UI
 * Description: VoiceOver's Headings and Links rotors in a note's text view: each flick moves to the next or the previous heading
 *              or link of the note (`NoteRotorItems`).
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 04/12/2026
 */

#if canImport(UIKit)
import UIKit

/// The system's Headings and Links rotors for a note, so that a person using VoiceOver jumps between a note's headings or links
/// rather than hearing every line in between. The system types give each its own, translated name.
@MainActor
enum NoteAccessibilityRotors {
    /// The two rotors, built for `textView`, which they keep no hold on.
    static func rotors(for textView: UITextView) -> [UIAccessibilityCustomRotor] {
        [rotor(.heading, for: textView, ranges: NoteRotorItems.headingRanges(in:)),
         rotor(.link, for: textView, ranges: NoteRotorItems.linkRanges(in:))]
    }

    private static func rotor(_ type: UIAccessibilityCustomRotor.SystemRotorType, for textView: UITextView,
                              ranges: @escaping (NSString) -> [NSRange]) -> UIAccessibilityCustomRotor {
        UIAccessibilityCustomRotor(systemType: type) { [weak textView] predicate in
            guard let textView else { return nil }
            // The note as it is now: a copy, as the storage's string changes with the next edit.
            let source = NSString(string: textView.textStorage.string)
            let current = predicate.currentItem.targetRange.map { range in nsRange(of: range, in: textView) }
                ?? (textView.isFirstResponder ? textView.selectedRange : nil)
            guard let next = NoteRotorItems.range(in: ranges(source), from: current, forward: predicate.searchDirection == .next),
                  let start = textView.position(from: textView.beginningOfDocument, offset: next.location),
                  let end = textView.position(from: start, offset: next.length),
                  let textRange = textView.textRange(from: start, to: end) else { return nil }
            return UIAccessibilityCustomRotorItemResult(targetElement: textView, targetRange: textRange)
        }
    }

    private static func nsRange(of range: UITextRange, in textView: UITextView) -> NSRange {
        let start = textView.offset(from: textView.beginningOfDocument, to: range.start)
        return NSRange(location: start, length: textView.offset(from: range.start, to: range.end))
    }
}
#endif
