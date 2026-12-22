/**
 * File: MathSnippetTabstops.swift
 * -------------------------------
 * Layer: Core
 * Description: The places of the expanded snippets still to fill in, which move with the text as it is typed.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

/// The tabstops of the snippets being filled in, in the order Tab visits them. A stop written
/// at several places of a snippet is one stop with several ranges, and what is typed in one
/// is typed in the others.
public struct MathSnippetTabstops: Equatable, Sendable {
    public private(set) var stops: [[NSRange]]
    /// The stop the selection is in.
    public private(set) var currentIndex = 0

    init(stops: [[NSRange]]) { self.stops = stops }

    /// The stop's ranges in the text's order.
    public var currentRanges: [NSRange] { stops.indices.contains(currentIndex) ? stops[currentIndex] : [] }

    /// Whether what is typed in the current stop is typed at other places too.
    public var isMirrored: Bool { currentRanges.count > 1 }

    // MARK: Following the text

    /// Moves the stops for a change of the text: `range` replaced by `length` units.
    public mutating func moveForChange(of range: NSRange, toLength length: Int) {
        for index in stops.indices {
            stops[index] = stops[index].map { stop in
                moved(stop, isBeforeCurrent: index < currentIndex, isCurrent: index == currentIndex, change: range, length: length)
            }
        }
    }

    private func moved(_ stop: NSRange, isBeforeCurrent: Bool, isCurrent: Bool, change: NSRange, length: Int) -> NSRange {
        let delta = length - change.length, start = stop.location, end = NSMaxRange(stop), changeEnd = NSMaxRange(change)
        let isInside = change.location >= start && changeEnd <= end
        // Typing at the edge of the stop being filled is typing in it; at the edge of
        // another, it stays outside.
        if isInside, isCurrent { return NSRange(location: start, length: stop.length + delta) }
        if isBeforeCurrent, change.location >= end { return stop }
        if changeEnd <= start { return NSRange(location: start + delta, length: stop.length) }
        if change.location >= end { return stop }
        if isInside { return NSRange(location: start, length: stop.length + delta) }
        let newStart = min(start, change.location + length), newEnd = changeEnd >= end ? change.location + length : end + delta
        return NSRange(location: newStart, length: max(0, newEnd - newStart))
    }

    /// Puts a new snippet's stops in the place of the one it was typed in.
    mutating func replaceCurrentStop(with newStops: [[NSRange]]) {
        if stops.indices.contains(currentIndex) { stops.replaceSubrange(currentIndex...currentIndex, with: newStops) } else { stops = newStops }
    }

    /// Finds the stop `selection` is in. False when the stops are done with: the selection
    /// left them, or it reached the last one.
    public mutating func follow(selection: NSRange) -> Bool {
        guard let index = stops.firstIndex(where: { ranges in ranges.contains { range in Self.contains(range, selection) } }) else { return false }
        currentIndex = index
        // The last stop holds nothing to come back to, unless it is typed at several places.
        return index < stops.count - 1 || isMirrored
    }

    private static func contains(_ range: NSRange, _ selection: NSRange) -> Bool {
        selection.location >= range.location && NSMaxRange(selection) <= NSMaxRange(range)
    }

    /// Whether a change of `range` takes every stop with it.
    public func areAll(inside range: NSRange) -> Bool {
        range.length > 0 && stops.allSatisfy { ranges in ranges.allSatisfy { stop in Self.contains(range, stop) } }
    }

    // MARK: Moving between stops

    /// What to select for the next or the previous stop; nil when there is none.
    public func selection(after selection: NSRange, backward: Bool) -> NSRange? {
        var index = currentIndex + (backward ? -1 : 1)
        while stops.indices.contains(index) {
            if let first = stops[index].first {
                // A selection already in that stop goes to its end.
                let target = stops[index].contains { range in Self.contains(range, selection) } ? NSRange(location: NSMaxRange(first), length: 0) : first
                if target != selection { return target }
            }
            index += backward ? -1 : 1
        }
        return nil
    }

    // MARK: Typing at several places

    /// `edit`, made in one range of the current stop, made in all of them, as one edit of
    /// the text. Nil when the stop has one range or the edit is not inside it.
    public func mirrored(_ edit: MarkdownTextEdit, in text: NSString) -> (edit: MarkdownTextEdit, tabstops: MathSnippetTabstops)? {
        guard isMirrored, let primary = currentRanges.first(where: { range in Self.contains(range, edit.range) }),
              let first = currentRanges.first, let last = currentRanges.last, NSMaxRange(last) <= text.length else { return nil }
        let content = text.substring(with: NSRange(location: primary.location, length: edit.range.location - primary.location)) + edit.replacement
            + text.substring(with: NSRange(location: NSMaxRange(edit.range), length: NSMaxRange(primary) - NSMaxRange(edit.range)))
        let contentLength = (content as NSString).length
        var replacement = "", position = first.location, primaryShift = 0
        for range in currentRanges {
            replacement += text.substring(with: NSRange(location: position, length: range.location - position)) + content
            position = NSMaxRange(range)
            if range.location < primary.location { primaryShift += contentLength - range.length }
        }
        var movedTabstops = self
        for range in currentRanges.reversed() { movedTabstops.moveForChange(of: range, toLength: contentLength) }
        let selection = NSRange(location: edit.selectionAfter.location + primaryShift, length: edit.selectionAfter.length)
        return (MarkdownTextEdit(range: NSRange(location: first.location, length: NSMaxRange(last) - first.location), replacement: replacement,
                                 selectionAfter: selection), movedTabstops)
    }
}
