/**
 * File: BaseFilterLineEditingTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The Filter sheet's line editors: a line removed is never written again, and a write never reaches the
 *              line that moved into its place.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/12/2026
 */
import XCTest
import GraphiteCore
@testable import GraphiteUI

final class BaseFilterLineEditingTests: XCTestCase {
    private func condition(_ name: String, is text: String) -> BaseFilterItem {
        .condition(BaseFilterCondition(property: .note(name), filterOperator: .isEqual, value: .text(text)))
    }

    func testRemovingAnExpressionLeavesTheConditionAfterItAsItWas() {
        var group = BaseFilterGroup(items: [.expression("price * 2 > 10"), condition("status", is: "x")])
        var line = BaseFilterLineEditing(path: [0], in: group)
        line.remove(from: &group)
        // The expression editor saves its text when it goes away, after the removal.
        XCTAssertFalse(line.replace(with: .expression("price * 2 > 10"), in: &group))
        XCTAssertEqual(group.items, [condition("status", is: "x")])
    }

    func testRemovingAConditionNeverWritesItsValueIntoTheNextCondition() {
        var group = BaseFilterGroup(items: [condition("status", is: "done"), condition("priority", is: "high")])
        var line = BaseFilterLineEditing(path: [0], in: group)
        line.remove(from: &group)
        // The condition editor commits its typed value when it goes away, after the removal.
        XCTAssertFalse(line.replace(with: condition("status", is: "done"), in: &group))
        XCTAssertFalse(line.replace(with: condition("priority", is: "done"), in: &group))
        XCTAssertEqual(group.items, [condition("priority", is: "high")])
        XCTAssertNil(line.line)
    }

    func testEditsFollowTheLineWhileItIsThere() {
        var group = BaseFilterGroup(items: [condition("status", is: "done"), .group(BaseFilterGroup(mode: .any, items: [condition("a", is: "1")]))])
        var nested = BaseFilterLineEditing(path: [1, 0], in: group)
        XCTAssertTrue(nested.replace(with: condition("a", is: "2"), in: &group))
        XCTAssertTrue(nested.replace(with: condition("a", is: "3"), in: &group))
        XCTAssertEqual(group.item(at: [1, 0]), condition("a", is: "3"))

        // Another line changed under the editor: the editor writes nothing over it.
        group.setItem(condition("b", is: "9"), at: [1, 0])
        XCTAssertFalse(nested.replace(with: condition("a", is: "4"), in: &group))
        XCTAssertEqual(group.item(at: [1, 0]), condition("b", is: "9"))
    }

    func testOnlyANewConditionWithoutAValueIsLeftOut() {
        let fromFile = BaseFilterGroup(BaseFilter.and([.expression(#"status == """#), .expression(#"x.contains("")"#), .expression(#"file.inFolder("")"#)]))
        XCTAssertEqual(fromFile.withoutUnfinishedConditions, fromFile, "Conditions read from the file keep their empty values.")
        var edited = fromFile
        _ = edited.append(.condition(.starting(on: .note("status"), kind: .text)), toGroupAt: [])
        XCTAssertEqual(edited.withoutUnfinishedConditions, fromFile)
    }

    /// HUNT-575: leaving a condition's page wrote its value again as trimmed text, so `" - "` became `"-"` and `5` became `"5"`.
    func testLeavingAConditionUnchangedKeepsItsValueAsWritten() throws {
        let separator = try XCTUnwrap(BaseFilterCondition(expressionText: #"file.name.contains(" - ")"#))
        XCTAssertNil(separator.value(typed: separator.value.fieldText, kind: .text))
        XCTAssertEqual(separator.value(typed: "draft ", kind: .text), .text("draft"))

        let total = try XCTUnwrap(BaseFilterCondition(expressionText: "formula.total > 5"))
        XCTAssertNil(total.value(typed: total.value.fieldText, kind: .text))
        XCTAssertEqual(total.value(typed: "6", kind: .text), .number(6))
        XCTAssertEqual(total.value(typed: "many", kind: .text), .text("many"))

        XCTAssertNil(BaseFilterCondition.starting(on: .note("status"), kind: .text).value(typed: " ", kind: .text))
        XCTAssertEqual(BaseFilterCondition(property: .file("tags"), filterOperator: .hasTag).value(typed: "#book", kind: .tag), .text("book"))
    }

    /// The calendar shows today as chosen for a new date condition, which was left out as unfinished without a tap on another day.
    func testADateConditionTakesTheDayItsCalendarShows() throws {
        let today = try XCTUnwrap(BaseFilterDay.date(from: "2026-12-22"))
        let new = BaseFilterCondition(property: .note("due"), filterOperator: .isLess)
        XCTAssertNil(new.comparedDay)
        XCTAssertEqual(new.value(leavingPageWithTyped: "", kind: .date, shownDay: today), .date("2026-12-22"))
        XCTAssertNil(new.value(leavingPageWithTyped: "", kind: .text, shownDay: today))

        let chosen = BaseFilterCondition(property: .note("due"), filterOperator: .isLess, value: .date("2026-12-01"))
        XCTAssertNil(chosen.value(leavingPageWithTyped: "", kind: .date, shownDay: today), "A day chosen before stays.")
    }

    /// Obsidian's filter editor writes a day as text and has conditions this page does not offer; the calendar showed today
    /// for them, and no condition was ticked.
    func testAConditionWrittenByObsidianShowsItsOwnDayAndComparison() throws {
        let day = try XCTUnwrap(BaseFilterDay.date(from: "2026-12-01"))
        let notOnDay = try XCTUnwrap(BaseFilterCondition(expressionText: #"due != "2026-12-01""#))
        XCTAssertEqual(notOnDay.comparedDay, day)
        XCTAssertEqual(notOnDay.offeredOperators(kind: .date).first, .isNotEqual)
        XCTAssertEqual(try XCTUnwrap(BaseFilterCondition(expressionText: #"due < "2026-12-01T10:30""#)).comparedDay, day)
        XCTAssertNil(try XCTUnwrap(BaseFilterCondition(expressionText: #"due == "soon""#)).comparedDay)

        let offered = BaseFilterOperator.operators(for: .date, isNoteProperty: true)
        XCTAssertEqual(BaseFilterCondition(property: .note("due"), filterOperator: .isLess).offeredOperators(kind: .date), offered)
    }
}
