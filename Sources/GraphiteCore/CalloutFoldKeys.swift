/**
 * File: CalloutFoldKeys.swift
 * ---------------------------
 * Layer: Core
 * Description: The keys a note's callouts are remembered by when the person opens or folds them.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 22/12/2026
 */

import Foundation

/// The keys under which a note's callouts are remembered as open or folded, and which of them hide a place in the note.
public enum CalloutFoldKeys {
    /// The key under which a callout's live expansion is remembered: its type and written
    /// title, the same for the reading view and Live Preview. Callouts that share a type and
    /// title are told apart by `occurrence`, the count of such callouts before it in the note
    /// (`calloutOccurrences(in:)`), so opening one does not open the others. The first has the
    /// key it always had.
    public static func calloutKey(type: String, title: String, occurrence: Int = 0) -> String {
        let key = type.lowercased() + "|" + title.trimmingCharacters(in: .whitespaces)
        return occurrence == 0 ? key : key + "|" + String(occurrence)
    }

    /// For each callout of `text`, nested ones included, how many callouts with the same type
    /// and title come before it: by the offset at which the line holding its header starts.
    /// The reading view and Live Preview both number callouts from here.
    public static func calloutOccurrences(in text: String) -> [Int: Int] {
        var occurrencesByHeaderLineStart: [Int: Int] = [:]
        var countsByKey: [String: Int] = [:]
        for callout in callouts(in: text) {
            let key = calloutKey(type: callout.header.type, title: callout.header.title)
            let occurrence = countsByKey[key, default: 0]
            countsByKey[key] = occurrence + 1
            occurrencesByHeaderLineStart[callout.headerLineStart] = occurrence
        }
        return occurrencesByHeaderLineStart
    }

    /// The keys of the collapsed callouts whose bodies hold `location`, outermost first: the
    /// callouts to expand so a picture or a line inside them shows. `calloutExpansion` holds the person's
    /// own expansions by `calloutKey`; a callout not in it starts as its marker says, or, written for one
    /// device, open on `device` only (`CalloutFolding.starting(type:written:on:)`).
    public static func collapsedCalloutKeys(hiding location: Int, in text: String, calloutExpansion: [String: Bool],
                                            device: CalloutDevice) -> [String] {
        var countsByKey: [String: Int] = [:]
        var keys: [String] = []
        for callout in callouts(in: text) {
            let baseKey = calloutKey(type: callout.header.type, title: callout.header.title)
            let occurrence = countsByKey[baseKey, default: 0]
            countsByKey[baseKey] = occurrence + 1
            guard let bodyRange = callout.bodyRange, NSLocationInRange(location, bodyRange) else { continue }
            let key = calloutKey(type: callout.header.type, title: callout.header.title, occurrence: occurrence)
            if !(calloutExpansion[key] ?? callout.startsExpanded(on: device)) { keys.append(key) }
        }
        return keys
    }

    private struct FoundCallout {
        let headerLineStart: Int
        let header: (type: String, title: String, folding: CalloutFolding, metadata: String)
        /// The lines of the body, nil when it has none.
        let bodyRange: NSRange?

        /// Whether it is open before the person folds or unfolds it, on `device`.
        func startsExpanded(on device: CalloutDevice) -> Bool {
            CalloutFolding.starting(type: header.type, written: header.folding, on: device) != .collapsed
        }
    }

    /// The callouts of `text` in document order, a callout before the ones in its body: found
    /// in quoted lines as the reading view finds them, outside `%%` comments.
    private static func callouts(in text: String) -> [FoundCallout] {
        let source = text as NSString
        var lines: [(text: String, range: NSRange)] = []
        source.enumerateSubstrings(in: NSRange(location: 0, length: source.length), options: [.byLines, .substringNotRequired]) { _, lineRange, enclosingRange, _ in
            lines.append((source.substring(with: lineRange), enclosingRange))
        }
        var found: [FoundCallout] = []
        findCallouts(in: lines, depth: 0, commentRanges: SortedRangeSet(ObsidianComments.commentRanges(inNoteText: text)), into: &found)
        return found
    }

    /// Finds callouts in quoted lines, as the reading view does; the callouts in the body of
    /// one are found in turn.
    private static func findCallouts(in lines: [(text: String, range: NSRange)], depth: Int, commentRanges: SortedRangeSet, into found: inout [FoundCallout]) {
        guard depth < 8 else { return }
        var index = 0
        while index < lines.count {
            guard let header = MarkdownQuoteSyntax.calloutHeader(in: lines[index].text),
                  !commentRanges.intersects(NSRange(location: lines[index].range.location, length: max(lines[index].range.length,
                      1))) else { index += 1; continue }
            let bodyLines = MarkdownQuoteSyntax.calloutBody(afterHeaderAt: index, lineCount: lines.count) { bodyIndex in lines[bodyIndex].text }
                .enumerated().map { bodyIndex, line in (text: line.content, range: lines[index + 1 + bodyIndex].range) }
            var bodyRange: NSRange?
            if let first = bodyLines.first, let last = bodyLines.last { bodyRange = NSUnionRange(first.range, last.range) }
            found.append(FoundCallout(headerLineStart: lines[index].range.location, header: header, bodyRange: bodyRange))
            findCallouts(in: bodyLines, depth: depth + 1, commentRanges: commentRanges, into: &found)
            index += 1 + bodyLines.count
        }
    }
}
