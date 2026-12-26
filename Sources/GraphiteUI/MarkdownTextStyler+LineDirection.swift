/**
 * File: MarkdownTextStyler+LineDirection.swift
 * --------------------------------------------
 * Layer: UI
 * Description: Which side a line of Live Preview starts from when letters it hides, such as the x of a done task, would
 *              turn it the other way.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 26/12/2026
 */

import Foundation
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// TextKit starts a line from the left or from the right after the first letter in it, also when Live Preview hides that
/// letter: `- [x] مهمة`, `[[Note|ملاحظة]]` and `~={#E03E3E}نص=~` were set from the left, unlike the lines around them.
/// Such a line takes the direction of the first letter outside its markup, whether or not the markup shows just now, so a
/// line does not change sides as the cursor enters it.
extension MarkdownTextStyler {
    /// Gives the lines whose markup has the first letter the direction of their text, in the parts inside `restyledRanges`,
    /// which hold base attributes. `colorMarkers` are the markers of colors, found apart from `spans`.
    func setDirectionOfLinesBeginningWithMarkup(_ spans: [MarkdownStyleSpan], colorMarkers: [NSRange], within restyledRanges: [NSRange],
                                                source: NSString, in textStorage: NSMutableAttributedString) {
        guard configuration.mode == .livePreview else { return }
        let markupRanges = (spans.filter(Self.isMarkupThatHides).map(\.range) + colorMarkers)
            .filter { markupRange in NSMaxRange(markupRange) <= source.length && FirstLetterDirection(in: markupRange, of: source) != nil }
            .sorted { first, second in first.location < second.location }
        var index = 0
        while index < markupRanges.count {
            let lineRange = source.lineRange(for: NSRange(location: markupRanges[index].location, length: 0))
            var markupOfLine: [NSRange] = []
            while index < markupRanges.count, markupRanges[index].location < NSMaxRange(lineRange) {
                markupOfLine.append(markupRanges[index])
                index += 1
            }
            guard let direction = Self.directionOfText(in: lineRange, outside: markupOfLine, of: source),
                  direction != FirstLetterDirection(in: lineRange, of: source) else { continue }
            for restyledRange in restyledRanges {
                let piece = NSIntersectionRange(restyledRange, lineRange)
                guard piece.length > 0 else { continue }
                let paragraphStyle = (textStorage.attribute(.paragraphStyle, at: piece.location, effectiveRange: nil) as? NSParagraphStyle)?
                    .mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                paragraphStyle.baseWritingDirection = direction == .rightToLeft ? .rightToLeft : .leftToRight
                textStorage.addAttribute(.paragraphStyle, value: paragraphStyle, range: piece)
            }
        }
    }

    /// Markup Live Preview hides or draws something else for, whose letters are not of the text a person reads.
    private static func isMarkupThatHides(_ span: MarkdownStyleSpan) -> Bool {
        span.style == .concealableMarker || span.style == .taskMarker || (span.style == .math && span.inlineElementRange != nil)
    }

    /// The direction of the first letter of the line outside `markupRanges`, which are in text order; nil without one.
    private static func directionOfText(in lineRange: NSRange, outside markupRanges: [NSRange], of source: NSString) -> FirstLetterDirection? {
        var location = lineRange.location
        for markupRange in markupRanges {
            let textBefore = NSRange(location: location, length: max(markupRange.location - location, 0))
            if let direction = FirstLetterDirection(in: textBefore, of: source) {
                return direction
            }
            location = max(location, NSMaxRange(markupRange))
        }
        guard location < NSMaxRange(lineRange) else { return nil }
        return FirstLetterDirection(in: NSRange(location: location, length: NSMaxRange(lineRange) - location), of: source)
    }
}
