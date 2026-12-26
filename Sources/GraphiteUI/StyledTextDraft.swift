/**
 * File: StyledTextDraft.swift
 * ---------------------------
 * Layer: UI
 * Description: A few lines of a note styled beside its text storage, so that only the styles that
 *              came out different are written to it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 26/12/2026
 */

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Stands in for a note's text storage while the lines around an edit are styled. It has the note's characters and, outside
/// those lines, its attributes; what is set on the lines themselves stays here until `writeDifferences()`.
///
/// Styling sets a line's attributes anew, and TextKit lays out and draws again every paragraph whose attributes are set,
/// equal or not: a typed letter had its own paragraph and the ones above and below laid out a second time, when as a rule
/// no style had changed.
final class StyledTextDraft: NSMutableAttributedString {
    private let textStorage: NSTextStorage
    /// The lines styled here, in the note.
    private let lines: NSRange
    private let styledLines: NSMutableAttributedString

    init(of lines: NSRange, in textStorage: NSTextStorage) {
        self.textStorage = textStorage
        self.lines = lines
        styledLines = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: lines))
        super.init()
    }

    /// A draft is of a text storage and is never read from an archive.
    required init?(coder: NSCoder) { nil }

    #if !canImport(UIKit)
    /// Nor from the pasteboard.
    required init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType) { nil }
    #endif

    // MARK: The note's characters

    override var string: String { textStorage.string }
    override var mutableString: NSMutableString { textStorage.mutableString }
    override var length: Int { textStorage.length }

    override func replaceCharacters(in range: NSRange, with string: String) {
        assertionFailure("Styling changes no characters.")
    }

    // MARK: Attributes

    private func isInLines(_ range: NSRange) -> Bool { range.location >= lines.location && NSMaxRange(range) <= NSMaxRange(lines) }

    private func inDraft(_ range: NSRange) -> NSRange { range.shifted(by: -lines.location) }

    override func attributes(at location: Int, effectiveRange range: NSRangePointer?) -> [NSAttributedString.Key: Any] {
        var effectiveRange = NSRange()
        let attributes: [NSAttributedString.Key: Any]
        if NSLocationInRange(location, lines) {
            attributes = styledLines.attributes(at: location - lines.location, effectiveRange: &effectiveRange)
            effectiveRange = effectiveRange.shifted(by: lines.location)
        } else {
            attributes = textStorage.attributes(at: location, effectiveRange: &effectiveRange)
            // The storage's run can reach into the lines, which have their own attributes here.
            let start = location >= NSMaxRange(lines) ? max(effectiveRange.location, NSMaxRange(lines)) : effectiveRange.location
            let end = location < lines.location ? min(NSMaxRange(effectiveRange), lines.location) : NSMaxRange(effectiveRange)
            effectiveRange = NSRange(location: start, length: end - start)
        }
        range?.pointee = effectiveRange
        return attributes
    }

    /// Does `change` to the parts of `range` in the lines here, and to those outside them in the note's own text: code
    /// below the lines is colored again when a comment is opened in them.
    private func change(_ range: NSRange, _ change: (NSMutableAttributedString, NSRange) -> Void) {
        guard !isInLines(range) else { return change(styledLines, inDraft(range)) }
        let inside = NSIntersectionRange(range, lines)
        if inside.length > 0 { change(styledLines, inDraft(inside)) }
        let before = NSRange(location: range.location, length: max(min(NSMaxRange(range), lines.location) - range.location, 0))
        let afterStart = max(range.location, NSMaxRange(lines))
        let after = NSRange(location: afterStart, length: max(NSMaxRange(range) - afterStart, 0))
        for outside in [before, after] where outside.length > 0 { change(textStorage, outside) }
    }

    override func setAttributes(_ attributes: [NSAttributedString.Key: Any]?, range: NSRange) {
        change(range) { text, part in text.setAttributes(attributes, range: part) }
    }

    override func addAttribute(_ name: NSAttributedString.Key, value: Any, range: NSRange) {
        change(range) { text, part in text.addAttribute(name, value: value, range: part) }
    }

    override func removeAttribute(_ name: NSAttributedString.Key, range: NSRange) {
        change(range) { text, part in text.removeAttribute(name, range: part) }
    }

    override func attributedSubstring(from range: NSRange) -> NSAttributedString {
        isInLines(range) ? styledLines.attributedSubstring(from: inDraft(range)) : super.attributedSubstring(from: range)
    }

    // MARK: Writing

    /// Sets on the note's text the attributes that came out different from those it has, and nothing else.
    /// Returns whether there were any.
    @discardableResult
    func writeDifferences() -> Bool {
        // As the text storage does to its own: the font of a character its line's font does not have, as an emoji's.
        styledLines.fixAttributes(in: NSRange(location: 0, length: styledLines.length))
        takeStoredDrawnStyles()
        var differences: [(range: NSRange, attributes: [NSAttributedString.Key: Any])] = []
        var location = 0
        while location < styledLines.length {
            var styledRun = NSRange(), storedRun = NSRange()
            let styled = styledLines.attributes(at: location, effectiveRange: &styledRun)
            let stored = textStorage.attributes(at: lines.location + location, effectiveRange: &storedRun)
            let end = min(NSMaxRange(styledRun), NSMaxRange(storedRun) - lines.location, styledLines.length)
            if !(styled as NSDictionary).isEqual(to: stored) {
                differences.append((NSRange(location: lines.location + location, length: end - location), styled))
            }
            location = end
        }
        for difference in differences { textStorage.setAttributes(difference.attributes, range: difference.range) }
        return !differences.isEmpty
    }

    /// Puts the note's own objects for what is drawn (`DrawnTextStyle`) in the place of those that draw the same over the same
    /// characters: each styling makes its own, and only then are the attributes equal. An object is taken or left for all the
    /// text it covers, however many runs its fonts and colors make of that, since one object is one formula or one box.
    private func takeStoredDrawnStyles() {
        for name in ConcealedReplacement.drawnStyleKeys {
            var taken: [(range: NSRange, style: NSObject)] = []
            styledLines.enumerateAttribute(name, in: NSRange(location: 0, length: styledLines.length)) { value, range, _ in
                guard let style = value as? any DrawnTextStyle else { return }
                var storedRange = NSRange()
                let stored = textStorage.attribute(name, at: lines.location + range.location, longestEffectiveRange: &storedRange, in: lines)
                guard let stored = stored as? NSObject, storedRange == range.shifted(by: lines.location), style.drawsTheSame(as: stored) else { return }
                taken.append((range, stored))
            }
            for (range, style) in taken { styledLines.addAttribute(name, value: style, range: range) }
        }
    }
}

/// What is drawn behind, over or in place of a run of text: a formula, a picture, a theme's shape. Two that draw the same
/// are not equal, because text with equal attributes is one run, and two formulas or pieces of one side by side are two.
/// The attributes that hold one are `ConcealedReplacement.drawnStyleKeys`.
protocol DrawnTextStyle: NSObject {
    func drawsTheSame(as other: NSObject) -> Bool
}
