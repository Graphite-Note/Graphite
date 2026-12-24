/**
 * File: RepeatingTasksTests.swift
 * -------------------------------
 * Layer: Tests
 * Description: The days a repeat rule gives, the next occurrence of a repeating task, and the edit that ticks it with the next
 *              one above it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
@testable import GraphiteCore

final class RepeatingTasksTests: XCTestCase {
    /// A Tuesday.
    private let today = CalendarDay(year: 2026, month: 12, day: 22)

    // MARK: Rules

    func testARuleGivesTheNextDayAfterAnother() throws {
        let cases: [(words: String, from: String, expected: String?)] = [
            ("every day", "2026-12-31", "2027-01-01"), ("every 3 days", "2026-12-22", "2026-12-25"),
            ("every week", "2026-12-22", "2026-12-29"), ("every 2 weeks", "2026-12-22", "2027-01-05"),
            ("every week on Friday", "2026-12-22", "2026-12-25"), ("every week on Tuesday", "2026-12-22", "2026-12-29"),
            ("every Tuesday, Thursday and Sunday", "2026-12-24", "2026-12-27"), ("every 2 weeks on Monday", "2026-12-22", "2027-01-04"),
            // A week starts on Monday, and every other one is left out.
            ("every 2 weeks on Monday", "2026-12-21", "2027-01-04"),
            ("every weekday", "2026-12-25", "2026-12-28"), ("every weekday", "2026-12-22", "2026-12-23"),
            ("every month", "2026-01-31", "2026-02-28"), ("every 6 months", "2026-08-31", "2027-02-28"),
            ("every month on the 31st", "2026-01-31", "2026-03-31"), ("every month on the last", "2026-01-31", "2026-02-28"),
            ("every month on the 1st and 15th", "2026-12-15", "2027-01-01"), ("every month on the 2nd last", "2026-12-22", "2026-12-30"),
            ("every month on the last Friday", "2026-12-22", "2026-12-25"), ("every month on the last Friday", "2026-12-25", "2027-01-29"),
            ("every month on the 1st Monday", "2026-12-22", "2027-01-04"), ("every month on the 5th Friday", "2026-12-22", "2027-01-29"),
            ("every year", "2028-02-29", "2029-02-28"), ("every January on the 15th", "2026-12-22", "2027-01-15"),
            ("every April and December on the 1st and 24th", "2026-12-22", "2026-12-24"), ("every april", "2026-12-22", "2027-04-22"),
            ("every February on the 29th", "2026-12-22", "2028-02-29"), ("every February on the 31st", "2026-12-22", nil),
            ("Every Week when done", "2026-12-22", "2026-12-29"),
        ]
        for (words, from, expected) in cases {
            let rule = try XCTUnwrap(TaskRepeatRule(words: words), words)
            XCTAssertEqual(rule.day(after: try XCTUnwrap(CalendarDay(isoText: from)))?.isoText, expected, "\(words), after \(from)")
        }
    }

    func testWordsThatAreNoRuleGiveNone() {
        for words in ["", "every", "week", "every 0 days", "every 2", "every blue moon", "every week for 3 times", "every week until January", "every week on",
                      "every month on Friday", "every day on the 1st", "every month on the 32nd", "every 5000 days", "every month on the 9th Friday"] {
            XCTAssertNil(TaskRepeatRule(words: words), words)
        }
    }

    // MARK: The next occurrence

    func testTheNextOccurrenceMovesEveryDayAndLeavesOutWhatBelongsToTheOneDone() {
        let cases = [
            ("- [ ] Water the plants 🔁 every week 📅 2026-12-20", "- [ ] Water the plants 🔁 every week 📅 2026-12-27"),
            // The rule counts from the due day; the others keep their distance to it.
            ("- [/] Report ⏫ 🔁 every month 🛫 2026-12-01 ⏳ 2026-12-10 📅 2026-12-15 ^weekly", "- [ ] Report ⏫ 🔁 every month 🛫 2027-01-01 ⏳ 2027-01-10 📅 2027-01-15"),
            ("- [ ] Backup 🔁 every 10 days when done 📅 2026-12-01", "- [ ] Backup 🔁 every 10 days when done 📅 2027-01-01"),
            ("- [ ] Stretch 🔁 every day #health", "- [ ] Stretch 🔁 every day #health"),
            ("- [ ] Plan 🆔 abc123 ⛔ def456,ghi789 🔁 every week ➕ 2026-12-15 📅 2026-12-22", "- [ ] Plan 🔁 every week ➕ 2026-12-22 📅 2026-12-29"),
            ("  > 2. [ ] Quoted 🔁 every Tuesday ⏳ 2026-12-22", "  > 2. [ ] Quoted 🔁 every Tuesday ⏳ 2026-12-29"),
        ]
        for (line, expected) in cases { XCTAssertEqual(RepeatingTasks.nextOccurrence(ofLine: line, doneOn: today), expected) }
        for line in ["- [ ] Once 📅 2026-12-22", "- [ ] Odd 🔁 now and then 📅 2026-12-22", "- Water 🔁 every week", "Text about 🔁 every week"] {
            XCTAssertNil(RepeatingTasks.nextOccurrence(ofLine: line, doneOn: today), line)
        }
    }

    // MARK: The edit

    /// The text and the selected words after the task whose status is at `status` in `text` is set to `x`.
    private func ticked(_ text: String, statusAt offset: Int, selecting words: String) -> (text: String, selection: String, edit: MarkdownTextEdit) {
        let source = text as NSString
        let tick = MarkdownTextEdit(range: NSRange(location: offset, length: 1), replacement: "x", selectionAfter: source.range(of: words))
        let edit = RepeatingTasks.addingNextOccurrences(to: tick, in: source, doneOn: today)
        let result = source.replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return (result as String, result.substring(with: edit.selectionAfter), edit)
    }

    func testTheNextOccurrenceIsWrittenAboveTheTaskInTheEditOfTheTick() {
        let text = "Intro\r\n- [ ] Water 🔁 every week 📅 2026-12-22 ^water\r\nLast"
        let status = (text as NSString).range(of: "[ ]").location + 1
        let result = ticked(text, statusAt: status, selecting: "Last")
        XCTAssertEqual(result.text, "Intro\r\n- [ ] Water 🔁 every week 📅 2026-12-29\r\n- [x] Water 🔁 every week 📅 2026-12-22 ^water\r\nLast")
        XCTAssertEqual(result.selection, "Last", "The selection stays on its text.")
        XCTAssertEqual(NSMaxRange(result.edit.range), status + 1, "Nothing after the tick is touched.")
        XCTAssertEqual(ticked(text, statusAt: status, selecting: "Intro").selection, "Intro")
        XCTAssertEqual(ticked(text, statusAt: status, selecting: "Water").selection, "Water")
    }

    func testATaskOnTheLastLineWithoutALineBreakGetsOne() {
        XCTAssertEqual(ticked("- [ ] Run 🔁 every day 📅 2026-12-22", statusAt: 3, selecting: "Run").text,
                       "- [ ] Run 🔁 every day 📅 2026-12-23\n- [x] Run 🔁 every day 📅 2026-12-22")
    }

    func testEveryRepeatingTaskTickedTogetherGetsItsNextOccurrence() {
        let text = "- [ ] A 🔁 every day 📅 2026-12-22\n- [ ] B\n- [x] C 🔁 every day 📅 2026-12-22\n- [ ] D 🔁 every week 📅 2026-12-22\nEnd" as NSString
        let tick = MarkdownEditing.togglingTask(in: text, selection: NSRange(location: 0, length: text.length - 4))
        let edit = RepeatingTasks.addingNextOccurrences(to: tick, in: text, doneOn: today)
        XCTAssertEqual(text.replacingCharacters(in: edit.range, with: edit.replacement),
                       "- [ ] A 🔁 every day 📅 2026-12-23\n- [x] A 🔁 every day 📅 2026-12-22\n- [x] B\n- [x] C 🔁 every day 📅 2026-12-22\n"
                           + "- [ ] D 🔁 every week 📅 2026-12-29\n- [x] D 🔁 every week 📅 2026-12-22\nEnd")
    }

    func testATaskTickedAgainGetsNoSecondNextOccurrence() {
        let text = "- [ ] Run 🔁 every day 📅 2026-12-23 ^reminder-aaaa1111\n- [ ] Run 🔁 every day 📅 2026-12-22\n"
        let secondStatus = (text as NSString).range(of: "- [ ]", options: .backwards).location + 3
        XCTAssertEqual(ticked(text, statusAt: secondStatus, selecting: "Run").text,
                       "- [ ] Run 🔁 every day 📅 2026-12-23 ^reminder-aaaa1111\n- [x] Run 🔁 every day 📅 2026-12-22\n")
    }

    func testANextOccurrenceThatIsDoneAlreadyIsNotWrittenAgain() {
        let done = "- [x] Run ➕ 2026-12-20 🔁 every day 📅 2026-12-23 ✅ 2026-12-21 ^run"
        let text = "\(done)\n- [ ] Run ➕ 2026-12-19 🔁 every day 📅 2026-12-22\n"
        let status = (text as NSString).range(of: "- [ ]").location + 3
        XCTAssertEqual(ticked(text, statusAt: status, selecting: "Run").text, "\(done)\n- [x] Run ➕ 2026-12-19 🔁 every day 📅 2026-12-22\n")

        // Two occurrences one under the other, ticked together: the lower one's next is the upper one.
        let both = "- [ ] Run 🔁 every day 📅 2026-12-23\n- [ ] Run 🔁 every day 📅 2026-12-22" as NSString
        let tick = MarkdownEditing.togglingTask(in: both, selection: NSRange(location: 0, length: both.length))
        let edit = RepeatingTasks.addingNextOccurrences(to: tick, in: both, doneOn: today)
        XCTAssertEqual(both.replacingCharacters(in: edit.range, with: edit.replacement),
                       "- [ ] Run 🔁 every day 📅 2026-12-24\n- [x] Run 🔁 every day 📅 2026-12-23\n- [x] Run 🔁 every day 📅 2026-12-22")
    }

    func testEditsThatTickNoRepeatingTaskStayAsTheyAre() {
        let text = "- [x] Run 🔁 every day 📅 2026-12-22\n- [ ] Once\n" as NSString
        let untick = MarkdownTextEdit(range: NSRange(location: 3, length: 1), replacement: " ", selectionAfter: NSRange(location: 0, length: 0))
        XCTAssertEqual(RepeatingTasks.addingNextOccurrences(to: untick, in: text, doneOn: today), untick)
        let tickOnce = MarkdownTextEdit(range: NSRange(location: text.range(of: "[ ]").location + 1, length: 1), replacement: "x", selectionAfter: NSRange(location: 0, length: 0))
        XCTAssertEqual(RepeatingTasks.addingNextOccurrences(to: tickOnce, in: text, doneOn: today), tickOnce)
        let typedLine = MarkdownTextEdit(range: NSRange(location: 0, length: 0), replacement: "New\n", selectionAfter: NSRange(location: 4, length: 0))
        XCTAssertEqual(RepeatingTasks.addingNextOccurrences(to: typedLine, in: text, doneOn: today), typedLine)
    }
}
