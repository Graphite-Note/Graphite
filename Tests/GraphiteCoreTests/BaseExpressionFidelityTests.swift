/**
 * File: BaseExpressionFidelityTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Bases formulas that Graphite once read in another way than Obsidian does.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
@testable import GraphiteCore

final class BaseExpressionFidelityTests: XCTestCase {
    private let note = BaseTestRecords.record("Library/202509201430.md", yaml: """
        title: Dune
        author: "[[People/Frank Herbert|Frank]]"
        due: 2025-09-20
        scores: {plot: 9, prose: 4}
        """, tags: ["book"], created: BaseTestRecords.fixedNow.addingTimeInterval(-3 * 86_400))
    private let author = BaseTestRecords.record("People/Frank Herbert.md", yaml: "Name: Frank Patrick Herbert")

    private func evaluate(_ sourceText: String) throws -> BaseValue {
        let evaluator = BaseEvaluator(formulas: [], environment: BaseTestRecords.environment(), thisRecord: nil, knownRecords: [note, author])
        return try evaluator.evaluate(sourceText: sourceText, for: note)
    }

    func testADurationIsComparedWithTextThatNamesOne() throws {
        XCTAssertEqual(try evaluate("now() - file.ctime < \"7d\""), .boolean(true))
        XCTAssertEqual(try evaluate("(now() - file.ctime) > \"1 week\""), .boolean(false))
        XCTAssertEqual(try evaluate("\"1 week\" >= duration(\"7d\")"), .boolean(true))
        XCTAssertEqual(try evaluate("duration(\"24h\") == \"1d\""), .boolean(true))
        XCTAssertEqual(try evaluate("duration(\"1d\") != \"soon\""), .boolean(true))
        XCTAssertEqual(try evaluate("duration(\"1d\") < \"soon\""), .boolean(false))
    }

    func testADateIsComparedWithANumberAsItsTimestamp() throws {
        XCTAssertEqual(try evaluate("file.ctime > 1700000000000"), .boolean(true))
        XCTAssertEqual(try evaluate("file.ctime <= file.ctime.timestamp"), .boolean(true))
    }

    func testDateReadsATimeWrittenInDigits() throws {
        XCTAssertEqual(try evaluate("date(\"20250920\") == due"), .boolean(true))
        XCTAssertEqual(try evaluate("date(file.basename).format(\"YYYY-MM-DD HH:mm\")"), .string("2025-09-20 14:30"))
        XCTAssertEqual(try evaluate("date(link(\"Journal/20250920\")) == due"), .boolean(true))
        for digits in ["20251320", "202509202460", "2025092", "2025092014"] {
            XCTAssertThrowsError(try evaluate("date(\"\(digits)\")"), digits)
        }
        XCTAssertEqual(try evaluate("\"20250920\" == due"), .boolean(false), "Only date() reads digits as a day.")
    }

    func testRegularExpressionsAreJavaScripts() throws {
        XCTAssertEqual(try evaluate(#""[[a]]".replace(/[[\]]/g, "")"#), .string("a"))
        XCTAssertEqual(try evaluate("/{/.matches(\"{b\") && /[&&]/.matches(\"&\") && /[^]/.matches(\"x\")"), .boolean(true))
        XCTAssertEqual(try evaluate(#"/^\w+$/.matches("é") || /\d/.matches("٣")"#), .boolean(false))
        XCTAssertEqual(try evaluate(#"/^a$/.matches("a\n")"#), .boolean(false))
        XCTAssertEqual(try evaluate(#"/^b$/m.matches("a\nb\nc") && /a.b/s.matches("a\nb")"#), .boolean(true))
        XCTAssertEqual(try evaluate(#""2024-01".replace(/(?<my_year>\d+)-(\d+)/, "$2/$<my_year>$<other>")"#), .string("01/2024"))
        XCTAssertEqual(try evaluate(#""party 👍 1F".replace(/[\u{1F300}-\u{1FAFF}]/gu, "!")"#), .string("party ! 1F"))
        XCTAssertEqual(try evaluate("/(?i:abc)d/.matches(\"ABCd\")"), .boolean(true))
        XCTAssertThrowsError(try evaluate("/(/.matches(\"a\")")) { error in
            XCTAssertEqual(error as? BaseExpressionError, .evaluation("Invalid regular expression /(/."))
        }
    }

    func testNamesOfFunctionsAndFieldsIgnoreCapitals() throws {
        XCTAssertEqual(try evaluate("file.hastag(\"book\") && file.infolder(\"Library\")"), .boolean(true))
        XCTAssertEqual(try evaluate("Today() == Now()"), .boolean(true))
        XCTAssertEqual(try evaluate("file.Basename + file[\"BaseName\"]"), .string("202509201430202509201430"))
        XCTAssertEqual(try evaluate("due.Year + duration(\"2d\").Days + title.Length"), .number(2_031))
        XCTAssertEqual(try evaluate("author.asfile().Folder"), .string("People"))
        XCTAssertEqual(try evaluate("author.Name"), .string("Frank Patrick Herbert"), "A link's fields are the linked note's properties.")
        XCTAssertEqual(BasePropertyIdentifier("file.mTime"), .file("mtime"))
        XCTAssertThrowsError(try evaluate("Unknown()")) { error in
            XCTAssertTrue("\(error)".contains("Unknown"), "A name that is no function stays as written.")
        }
    }

    func testTextFunctionsOfALinkReadWhatItNames() throws {
        XCTAssertEqual(try evaluate("author.contains(\"herbert\") && author.startsWith(\"People/\")"), .boolean(true))
        XCTAssertEqual(try evaluate("author.split(\"/\")[1]"), .string("Frank Herbert"))
        XCTAssertEqual(try evaluate("link(\"Note\", \"Label\").contains(\"Label\")"), .boolean(false))
        XCTAssertEqual(try evaluate("author.isType(\"string\") && author.isType(\"link\")"), .boolean(true))
    }

    func testAnObjectIsFilteredAndMapped() throws {
        XCTAssertEqual(try evaluate("scores.filter(value > 5).keys()"), .list([.string("plot")]))
        XCTAssertEqual(try evaluate("scores.map(key + \" \" + value).join(\", \")"), .string("plot 9, prose 4"))
        XCTAssertEqual(try evaluate("scores.values().map(value * 2)"), .list([.number(18), .number(8)]))
    }

    func testAnEmptyPositionGivesAnEmptyValue() throws {
        XCTAssertEqual(try evaluate("[1, 2][missing]"), .null)
        XCTAssertEqual(try evaluate("title[missing]"), .null)
    }

    func testARelativeDateIsSortedAsADate() throws {
        let hoursAgo = [30.0, 2, 200]
        let records = hoursAgo.enumerated().map { position, hours in
            BaseTestRecords.record("Notes/\(position).md", modified: BaseTestRecords.fixedNow.addingTimeInterval(-hours * 3_600))
        }
        let definition = try BaseDefinition.parse("""
            formulas:
              changed: file.mtime.relative()
            views:
              - type: table
                name: Recent
                order: [file.name, formula.changed]
                sort:
                  - property: formula.changed
                    direction: DESC
            """)
        let result = BaseQueryEngine(definition: definition, environment: BaseTestRecords.environment(), thisRecord: nil).run(viewIndex: 0, records: records)
        XCTAssertEqual(result.rows.map(\.path.stem), ["1", "0", "2"])
        XCTAssertEqual(result.rows.map { row in row.cells.last?.value?.displayText }, ["2 hours ago", "a day ago", "8 days ago"])
        XCTAssertEqual(try evaluate("\"Changed \" + (now() - \"3 days\").relative()"), .string("Changed 3 days ago"))
    }

    /// Two notes changed two days ago, at different times, were one group, and Earliest showed "8 days ago".
    func testARelativeDateIsGroupedAndSummarizedAsADate() throws {
        let records = [48.0, 49, 49, 200].enumerated().map { position, hours in
            BaseTestRecords.record("Notes/\(position).md", modified: BaseTestRecords.fixedNow.addingTimeInterval(-hours * 3_600))
        }
        func result(_ groupBy: String) throws -> BaseQueryResult {
            let definition = try BaseDefinition.parse("""
                formulas:
                  changed: file.mtime.relative()
                views:
                  - type: table
                    name: Recent
                    order: [file.name, formula.changed]
                    \(groupBy)
                    summaries:
                      formula.changed: Earliest
                """)
            return BaseQueryEngine(definition: definition, environment: BaseTestRecords.environment(), thisRecord: nil).run(viewIndex: 0, records: records)
        }
        let grouped = try result("groupBy: {property: formula.changed, direction: DESC}")
        XCTAssertEqual(grouped.groups.map { group in group.key?.value?.displayText }, ["2 days ago", "2 days ago", "8 days ago"])
        XCTAssertEqual(grouped.groups.map(\.rows.count), [1, 2, 1])
        let summary = try XCTUnwrap(try result("limit: 9").summaries[.formula("changed")]?.value.value)
        guard case .date(let earliest) = summary else { return XCTFail("\(summary)") }
        XCTAssertNil(earliest.relativeText)
        XCTAssertEqual(earliest.date, BaseTestRecords.fixedNow.addingTimeInterval(-200 * 3_600))
        XCTAssertEqual(BaseSummaryCalculator.summarize("Unique", values: grouped.groups.compactMap { group in group.key?.value }), .number(3))
    }

    func testFileNoteFormulaAndThisAreReadWhateverTheirCapitals() throws {
        let evaluator = BaseEvaluator(formulas: [BaseFormula(name: "total", sourceText: "Note.scores.plot + 1")], environment: BaseTestRecords.environment(),
                                      thisRecord: author, knownRecords: [note, author])
        let expected: [String: BaseValue] = [
            "File.name": .string("202509201430"), "FILE.Name": .string("202509201430"), "File.properties.title": .string("Dune"),
            "Note[\"title\"]": .string("Dune"), "Formula.total": .number(10), "This.file.basename": .string("Frank Herbert"),
            "this.File.Path": .string("People/Frank Herbert.md"), "This[\"File\"].path": .string("People/Frank Herbert.md"),
            "This.Note.Name": .string("Frank Patrick Herbert")
        ]
        for (sourceText, value) in expected { XCTAssertEqual(try evaluator.evaluate(sourceText: sourceText, for: note), value, sourceText) }
    }
}
