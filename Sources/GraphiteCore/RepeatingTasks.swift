/**
 * File: RepeatingTasks.swift
 * --------------------------
 * Layer: Core
 * Description: The next occurrence of a repeating task (`- [ ] Water the plants 🔁 every week 📅 2026-12-22`), written above it
 *              in the edit that ticks it, as the Tasks plugin does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation

/// Every way of ticking a task makes a `MarkdownTextEdit`; `addingNextOccurrences` widens that edit, so one Undo takes back
/// the tick and the new line together.
public enum RepeatingTasks {
    private static let taskPattern = RepeatingTaskPattern.task.compiled()
    private static let rulePattern = RepeatingTaskPattern.rule.compiled()
    private static let datePattern = RepeatingTaskPattern.date.compiled()
    private static let createdPattern = RepeatingTaskPattern.created.compiled()
    private static let droppedPattern = RepeatingTaskPattern.dropped.compiled()
    private static let blockIdentifierPattern = TaskReminderPattern.blockIdentifier.compiled()

    /// The rule of a task line; nil for a task that does not repeat, or in words no rule is read from.
    public static func rule(ofLine line: String) -> TaskRepeatRule? {
        guard line.contains("🔁") else { return nil }
        let source = line as NSString
        guard let match = rulePattern.firstMatch(in: line, range: NSRange(location: 0, length: source.length)) else { return nil }
        return TaskRepeatRule(words: source.substring(with: match.range(at: 1)))
    }

    /// A task's words without its rule. Words after 🔁 that are no rule stay: they may be the task itself.
    static func withoutRule(_ words: String) -> String {
        guard words.contains("🔁") else { return words }
        let source = words as NSString
        return rulePattern.matches(in: words, range: NSRange(location: 0, length: source.length)).reversed().reduce(words) { remaining, match in
            guard TaskRepeatRule(words: source.substring(with: match.range(at: 1))) != nil else { return remaining }
            return (remaining as NSString).replacingCharacters(in: match.range, with: " ")
        }
    }

    /// The open task that follows `line`, a repeating task done on `completionDay`; nil when the task does not repeat.
    ///
    /// The rule counts from the due day, else the scheduled, else the start day, and the others keep their distance to it. A
    /// task without a day repeats without one. What belongs to the one task is left out: its done day, its block ID and what it
    /// depends on.
    public static func nextOccurrence(ofLine line: String, doneOn completionDay: CalendarDay) -> String? {
        guard let rule = rule(ofLine: line) else { return nil }
        var next = line
        let days = dayFields(in: next)
        if let reference = ["📅", "⏳", "🛫"].lazy.compactMap({ sign in days.first { field in field.sign == sign }?.day }).first {
            guard let nextReference = rule.day(after: rule.countsFromCompletion ? completionDay : reference) else { return nil }
            let distance = dayCount(from: reference, to: nextReference)
            for field in days.reversed() {
                next = (next as NSString).replacingCharacters(in: field.dayRange, with: field.day.adding(days: distance, in: TaskRepeatRule.calendar).isoText)
            }
        }
        next = replacing(blockIdentifierPattern, in: next, with: "")
        next = replacing(droppedPattern, in: next, with: "")
        next = replacing(createdPattern, in: next, with: "$1" + completionDay.isoText)
        guard let match = taskPattern.firstMatch(in: next, range: NSRange(location: 0, length: (next as NSString).length)) else { return nil }
        return (next as NSString).replacingCharacters(in: match.range(at: 2), with: " ")
    }

    /// `edit` with the next occurrence of each repeating task it ticks, written above the task. An edit that ticks none is
    /// given back as it is, and so is one that adds or removes lines, which is no tick.
    public static func addingNextOccurrences(to edit: MarkdownTextEdit, in text: NSString, doneOn completionDay: CalendarDay) -> MarkdownTextEdit {
        guard edit.range.location >= 0, NSMaxRange(edit.range) <= text.length, !edit.replacement.isEmpty else { return edit }
        let lines = text.lineRange(for: edit.range)
        let oldText = text.substring(with: lines)
        // Most ticks end here: no task of these lines repeats.
        guard oldText.contains("🔁") else { return edit }
        let editInLines = NSRange(location: edit.range.location - lines.location, length: edit.range.length)
        let oldLines = lineRanges(in: oldText)
        let newText = (oldText as NSString).replacingCharacters(in: editInLines, with: edit.replacement)
        let newLines = lineRanges(in: newText)
        guard oldLines.count == newLines.count else { return edit }

        var widenedText = "", insertions: [(location: Int, length: Int)] = [], copiedUntil = 0
        var lineAbove = lines.location > 0 ? text.substring(with: text.lineRange(for: NSRange(location: lines.location - 1, length: 0))) : ""
        for (oldLine, newLine) in zip(oldLines, newLines) {
            let oldContent = (oldText as NSString).substring(with: oldLine.content), newContent = (newText as NSString).substring(with: newLine.content)
            defer { lineAbove = newContent }
            guard isOpen(oldContent), isDone(newContent), let next = nextOccurrence(ofLine: oldContent, doneOn: completionDay) else { continue }
            // Ticked, unticked and ticked again: the next occurrence is there already, done or not.
            guard !isSameOccurrence(lineAbove, next) else { continue }
            let lineBreak = oldLine.lineBreak.isEmpty ? lineBreakBefore(lines.location, in: text) : oldLine.lineBreak
            let unchanged = NSRange(location: copiedUntil, length: newLine.content.location - copiedUntil)
            widenedText += (newText as NSString).substring(with: unchanged) + next + lineBreak
            copiedUntil = newLine.content.location
            insertions.append((lines.location + newLine.content.location, ((next + lineBreak) as NSString).length))
        }
        guard let firstInsertion = insertions.first else { return edit }
        widenedText += (newText as NSString).substring(from: copiedUntil)

        // Only from the first new line to the end of the edit: what follows stays out of the edit.
        let start = min(firstInsertion.location, edit.range.location)
        let unchangedEnd = NSMaxRange(lines) - NSMaxRange(edit.range)
        let widened = widenedText as NSString
        let replacementRange = NSRange(location: start - lines.location, length: widened.length - unchangedEnd - (start - lines.location))
        func moved(_ location: Int) -> Int {
            location + insertions.filter { insertion in insertion.location <= location }.reduce(0) { sum, insertion in sum + insertion.length }
        }
        let selectionStart = moved(edit.selectionAfter.location)
        return MarkdownTextEdit(range: NSRange(location: start, length: NSMaxRange(edit.range) - start), replacement: widened.substring(with: replacementRange),
                                selectionAfter: NSRange(location: selectionStart, length: moved(NSMaxRange(edit.selectionAfter)) - selectionStart))
    }

    // MARK: Reading a line

    private struct DayField {
        let sign: String
        let day: CalendarDay
        let dayRange: NSRange
    }

    private static func dayFields(in line: String) -> [DayField] {
        let source = line as NSString
        return datePattern.matches(in: line, range: NSRange(location: 0, length: source.length)).compactMap { match in
            guard let day = CalendarDay(isoText: source.substring(with: match.range(at: 2))) else { return nil }
            let sign = source.substring(with: match.range(at: 1))
            return DayField(sign: ["📆", "🗓"].contains(sign) ? "📅" : (sign == "⌛" ? "⏳" : sign), day: day, dayRange: match.range(at: 2))
        }
    }

    private static func status(of line: String) -> String? {
        taskPattern.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)).map { match in
            (line as NSString).substring(with: match.range(at: 2))
        }
    }

    /// Whether two lines are one occurrence of a task, whatever became of one of them since: a block ID, a tick with its done
    /// day, another day it was written down.
    private static func isSameOccurrence(_ first: String, _ second: String) -> Bool {
        func compared(_ line: String) -> String {
            var words = replacing(blockIdentifierPattern, in: line.trimmingCharacters(in: .newlines), with: "")
            words = replacing(droppedPattern, in: words, with: "")
            words = replacing(createdPattern, in: words, with: "$1")
            return replacing(taskPattern, in: words, with: "$1 $3").trimmingCharacters(in: .whitespaces)
        }
        return compared(first) == compared(second)
    }

    private static func isOpen(_ line: String) -> Bool { [" ", "/"].contains(status(of: line)) }
    private static func isDone(_ line: String) -> Bool { ["x", "X"].contains(status(of: line)) }

    private static func replacing(_ pattern: NSRegularExpression, in line: String, with template: String) -> String {
        pattern.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: template)
    }

    private static func dayCount(from first: CalendarDay, to second: CalendarDay) -> Int {
        guard let start = first.startDate(in: TaskRepeatRule.calendar), let end = second.startDate(in: TaskRepeatRule.calendar) else { return 0 }
        return TaskRepeatRule.calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    private static func lineRanges(in text: String) -> [(content: NSRange, lineBreak: String)] {
        let source = text as NSString
        var ranges: [(content: NSRange, lineBreak: String)] = [], location = 0
        while location < source.length {
            var end = 0, contentsEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            ranges.append((NSRange(location: location, length: contentsEnd - location),
                           source.substring(with: NSRange(location: contentsEnd, length: end - contentsEnd))))
            location = end
        }
        return ranges
    }

    /// The line break the note uses above its last line, which has none of its own.
    private static func lineBreakBefore(_ location: Int, in text: NSString) -> String {
        location >= 2 && text.substring(with: NSRange(location: location - 2, length: 2)) == "\r\n" ? "\r\n" : "\n"
    }
}

/// The constant patterns of `RepeatingTasks`; `StaticPatternTests` compiles every case.
enum RepeatingTaskPattern: String, StaticPatternSet {
    /// A task, in a quote or callout too: what is before its status, the status, and the rest.
    case task = #"^(\s*(?:>\s*)*(?:[-*+]|[0-9]{1,9}[.)])\s+\[)([^\]\n])(\](?:\s.*)?)$"#
    /// The words of the rule, up to the next sign.
    case rule = #"🔁\x{FE0F}?[ \t]*([A-Za-z0-9, !]+)"#
    /// The due, scheduled and start day.
    case date = #"(📅|📆|🗓|⏳|⌛|🛫)\x{FE0F}?[ \t]*(\d{4}-\d{2}-\d{2})"#
    /// The day the task was written down: for the next one, the day this one is done.
    case created = #"(➕\x{FE0F}?[ \t]*)\d{4}-\d{2}-\d{2}"#
    /// The done and cancelled day, the task's ID and the IDs it waits for.
    case dropped = #"[ \t]*(?:[✅❌][ \t]*\d{4}-\d{2}-\d{2}|🆔[ \t]*[\w-]+|⛔\x{FE0F}?[ \t]*[\w-]+(?:[ \t]*,[ \t]*[\w-]+)*)"#
}
