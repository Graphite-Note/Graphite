/**
 * File: BaseFilterBuilderTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Filters built from pickers: the expressions each condition writes, reading them back, groups of all,
 *              any and none, and what the file holds afterwards.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */
import XCTest
@testable import GraphiteCore

final class BaseFilterBuilderTests: XCTestCase {
    // MARK: Conditions

    func testEachConditionWritesTheExpressionObsidianReads() {
        let status = BasePropertyIdentifier.note("status")
        let expectations: [(BaseFilterCondition, String)] = [
            (BaseFilterCondition(property: status, filterOperator: .isEqual, value: .text("done")), #"status == "done""#),
            (BaseFilterCondition(property: status, filterOperator: .doesNotContain, value: .text("x")), #"!status.contains("x")"#),
            (BaseFilterCondition(property: status, filterOperator: .isNotEmpty), "!status.isEmpty()"),
            (BaseFilterCondition(property: .note("rating"), filterOperator: .isGreaterOrEqual, value: .number(4)), "rating >= 4"),
            (BaseFilterCondition(property: .note("due"), filterOperator: .isLess, value: .date("2026-12-01")), #"due < date("2026-12-01")"#),
            (BaseFilterCondition(property: .note("done"), filterOperator: .isChecked), "done == true"),
            (BaseFilterCondition(property: .file("folder"), filterOperator: .isInFolder, value: .text("Books")), #"file.inFolder("Books")"#),
            (BaseFilterCondition(property: .file("tags"), filterOperator: .doesNotHaveTag, value: .text("draft")), #"!file.hasTag("draft")"#),
            (BaseFilterCondition(property: .note("status"), filterOperator: .hasProperty), #"file.hasProperty("status")"#),
            (BaseFilterCondition(property: .file("name"), filterOperator: .startsWith, value: .text("Week")), #"file.name.startsWith("Week")"#),
        ]
        for (condition, expected) in expectations {
            XCTAssertEqual(condition.expressionText, expected)
            XCTAssertNoThrow(try BaseExpression.parse(condition.expressionText), expected)
        }
    }

    func testEveryConditionIsReadBackAsItWasBuilt() {
        let properties: [BasePropertyIdentifier] = [.note("status"), .note("due date"), .note("file"), .file("name"), .formula("total")]
        for property in properties {
            for filterOperator in BaseFilterOperator.allCases {
                let value: BaseFilterValue = filterOperator.needsValue ? .text("a \"quoted\" \\ value") : .none
                var condition = BaseFilterCondition(property: property, filterOperator: filterOperator, value: value)
                switch filterOperator {
                case .isInFolder, .isNotInFolder: condition.property = .file("folder")
                case .hasTag, .doesNotHaveTag: condition.property = .file("tags")
                case .hasProperty, .doesNotHaveProperty: condition.property = .note(property.name)
                default: break
                }
                XCTAssertEqual(BaseFilterCondition(expressionText: condition.expressionText), condition, condition.expressionText)
            }
        }
    }

    func testNumbersAndDaysAreReadBackWithTheirType() {
        XCTAssertEqual(BaseFilterCondition(expressionText: "price < -2.5")?.value, .number(-2.5))
        XCTAssertEqual(BaseFilterCondition(expressionText: #"note.due >= date("2027-01-31")"#)?.value, .date("2027-01-31"))
        XCTAssertEqual(BaseFilterCondition(expressionText: #"note["due date"] == "x""#)?.property, .note("due date"))
    }

    func testAPropertyWhoseNameIsNotAPlainWordIsWrittenAsANoteSubscript() {
        XCTAssertEqual(BaseFilterCondition.reference(to: .note("due date")), #"note["due date"]"#)
        XCTAssertEqual(BaseFilterCondition.reference(to: .note("file")), #"note["file"]"#)
        XCTAssertEqual(BaseFilterCondition.reference(to: .note("état")), #"note["état"]"#)
        XCTAssertEqual(BaseFilterCondition.reference(to: .note("status_2")), "status_2")
    }

    func testExpressionsThePickersCannotShowStayTyped() {
        for expression in ["price * 2 > 10", "status == other", #"status == "a" || status == "b""#, #"!status.startsWith("x")"#,
                           #"file.hasTag("a", "b")"#, "formula.total", #"due < date("next week")"#, "this.file.name == file.name"] {
            XCTAssertNil(BaseFilterCondition(expressionText: expression), expression)
        }
    }

    func testOperatorsOfferedFollowThePropertysKind() {
        XCTAssertEqual(BaseFilterOperator.operators(for: .checkbox, isNoteProperty: true), [.isChecked, .isNotChecked])
        XCTAssertTrue(BaseFilterOperator.operators(for: .text, isNoteProperty: true).contains(.hasProperty))
        XCTAssertFalse(BaseFilterOperator.operators(for: .text, isNoteProperty: false).contains(.hasProperty))
        XCTAssertEqual(BaseFilterOperator.isLess.title(for: .date), "is before")
        XCTAssertEqual(BaseFilterOperator.isLess.title(for: .number), "is less than")
        XCTAssertEqual(BaseFilterValueKind.of(.note("due"), declaredType: .datetime), .date)
        XCTAssertEqual(BaseFilterValueKind.of(.file("folder"), declaredType: nil), .folder)
    }

    // MARK: Groups

    func testGroupsReadAndWriteAllAnyAndNone() {
        let filter = BaseFilter.and([
            .expression(#"file.inFolder("Books")"#),
            .or([.expression(#"status == "reading""#), .expression("rating >= 4")]),
            .not([.expression(#"file.hasTag("draft")"#)]),
            .expression("price * 2 > 10"),
        ])
        let group = BaseFilterGroup(filter)
        XCTAssertEqual(group.mode, .all)
        XCTAssertEqual(group.conditionCount, 5)
        guard case .group(let anyGroup) = group.items[1], case .group(let noneGroup) = group.items[2] else { return XCTFail("Groups were not read") }
        XCTAssertEqual(anyGroup.mode, .any)
        XCTAssertEqual(noneGroup.mode, .none)
        XCTAssertEqual(group.items[3], .expression("price * 2 > 10"))
        XCTAssertEqual(group.filterOrNil, filter)
    }

    func testAGroupWithNothingInItRemovesTheFilters() {
        XCTAssertNil(BaseFilterGroup(mode: .any, items: [.expression("  "), .group(BaseFilterGroup())]).filterOrNil)
        XCTAssertEqual(BaseFilterGroup(.expression("a == 1")).items, [.condition(BaseFilterCondition(property: .note("a"), filterOperator: .isEqual,
                                                                                                    value: .number(1)))])
    }

    // MARK: The file

    func testFiltersAreWrittenAsNestedListsThatReadBackTheSame() throws {
        let filter = BaseFilter.or([.expression(#"status == "done""#), .not([.expression(#"file.hasTag("draft")"#)])])
        var editor = try BaseDefinitionEditor(yaml: "views:\n  - type: table\n    name: Table\n")
        try editor.setFilter(filter, scope: .view(0))
        try editor.setFilter(.and([.expression(#"file.ext == "md""#)]), scope: .everyView)
        let yaml = try editor.yaml()
        let definition = try BaseDefinition.parse(yaml)
        XCTAssertEqual(definition.views.first?.filters, filter)
        XCTAssertEqual(definition.filters, .and([.expression(#"file.ext == "md""#)]))
        XCTAssertTrue(yaml.contains("    filters:\n      or:\n        - status == \"done\"\n        - not:\n"), yaml)

        var removingEditor = try BaseDefinitionEditor(yaml: yaml)
        try removingEditor.setFilter(nil, scope: .everyView)
        XCTAssertNil(try BaseDefinition.parse(removingEditor.yaml()).filters)
    }

    func testDisplayNamesAndSummariesKeepTheEntryAsWritten() throws {
        var editor = try BaseDefinitionEditor(yaml: "properties:\n  status:\n    displayName: State\n    width: 3\nviews:\n  - type: table\n    name: T\n")
        editor.setDisplayName("Progress", for: .note("status"))
        editor.setDisplayName("Price", for: .note("price"))
        try editor.setSummary("Sum", for: .note("price"), forViewAt: 0)
        let definition = try BaseDefinition.parse(editor.yaml())
        XCTAssertEqual(definition.displayNames[.note("status")], "Progress")
        XCTAssertEqual(definition.displayNames[.note("price")], "Price")
        XCTAssertEqual(definition.views.first?.summaries[.note("price")], "Sum")
        XCTAssertTrue(try editor.yaml().contains("  status:\n    displayName: Progress\n    width: 3\n"))

        editor.setDisplayName(nil, for: .note("price"))
        try editor.setSummary(nil, for: .note("price"), forViewAt: 0)
        XCTAssertFalse(try editor.yaml().contains("price"))
    }

    // MARK: A new base

    func testANewBaseIsUnconfiguredUntilItShowsSomething() throws {
        XCTAssertTrue(BaseStarterChoice.isUnconfigured(try BaseDefinition.parse("views:\n  - type: table\n    name: Table\n")))
        XCTAssertTrue(BaseStarterChoice.isUnconfigured(try BaseDefinition.parse("")))
        XCTAssertFalse(BaseStarterChoice.isUnconfigured(try BaseDefinition.parse("filters: file.ext == \"md\"\n")))
        XCTAssertFalse(BaseStarterChoice.isUnconfigured(try BaseDefinition.parse("views:\n  - type: table\n    name: T\n    order: [file.name]\n")))
        XCTAssertFalse(BaseStarterChoice.isUnconfigured(try BaseDefinition.parse("views:\n  - type: cards\n    name: Cards\n")))
    }

    func testEachStarterChoiceWritesAFilterThePickersCanShow() {
        let choices: [BaseStarterChoice] = [.folder("Reading/Books"), .tag("#book"), .property("due date"), .everyNote]
        for choice in choices {
            let group = BaseFilterGroup(choice.filter)
            XCTAssertTrue(group.items.allSatisfy { item in if case .condition = item { true } else { false } }, "\(choice)")
        }
        XCTAssertEqual(BaseStarterChoice.tag("#book").filter, .and([.expression(#"file.hasTag("book")"#)]))
    }

    func testTheFirstTableShowsThePropertiesMostNotesShare() throws {
        func record(_ name: String, _ keys: [String]) throws -> BaseFileRecord {
            BaseFileRecord(path: try VaultPath(name + ".md"), size: 0, createdDate: .now, modifiedDate: .now,
                           properties: keys.map { key in BaseFrontmatterEntry(key: key, node: .scalar(text: "x", isPlain: true)) })
        }
        let records = [try record("A", ["author", "rating", "cssclasses", "rare"]), try record("B", ["author", "rating"]),
                       try record("C", ["author"]), try record("D", ["author", "icon"])]
        XCTAssertEqual(BaseStarterChoice.everyNote.firstColumns(records: records), [.file("name"), .note("author"), .note("rating")])
        XCTAssertEqual(BaseStarterChoice.property("rare").firstColumns(records: records),
                       [.file("name"), .note("rare"), .note("author"), .note("rating")])
        XCTAssertEqual(BaseStarterChoice.everyNote.firstColumns(records: []), [.file("name")])
    }

    /// Half the notes with `Rating` and half with `rating` gave the first table that column twice; a third each, none.
    func testTheFirstTableShowsAPropertyWrittenInDifferentCapitalsOnce() throws {
        func records(_ keys: [String]) throws -> [BaseFileRecord] {
            try keys.enumerated().map { index, key in
                BaseFileRecord(path: try VaultPath("\(index).md"), size: 0, createdDate: .now, modifiedDate: .now,
                               properties: [BaseFrontmatterEntry(key: key, node: .scalar(text: "x", isPlain: true))])
            }
        }
        XCTAssertEqual(BaseStarterChoice.everyNote.firstColumns(records: try records(["Rating", "rating"])), [.file("name"), .note("Rating")])
        XCTAssertEqual(BaseStarterChoice.property("rating").firstColumns(records: try records(["Rating", "rating"])), [.file("name"), .note("rating")])
        XCTAssertEqual(BaseStarterChoice.everyNote.firstColumns(records: try records(["due", "Due", "DUE", "other"])), [.file("name"), .note("due")])
    }
}
