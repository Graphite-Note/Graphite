/**
 * File: UiBasesRecordReuseTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: A base query reuses the records of files that did not change since the last one.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteIndex
import GraphiteTestSupport

final class UiBasesRecordReuseTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private let everyFile = BaseRecordPrefilter()

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "UiBasesReuseVault", for: self).root
        index = try VaultIndex(databaseURL: vault.appendingPathExtension("cache").appendingPathComponent("index.sqlite"))
    }

    private func write(_ text: String, to relativePath: String) throws {
        try Data(text.utf8).write(to: vault.appendingPathComponent(relativePath))
    }

    func testReusedRecordsMatchAFullLoadAndOnlyChangedFilesAreReadAgain() async throws {
        try write("---\nstatus: open\n---\nSee [[B]]", to: "A.md")
        try write("---\nstatus: done\n---\n#tag", to: "B.md")
        try write("---\nstatus: open\n---\n", to: "C.md")
        _ = try await index.reconcile(root: vault)

        let first = try await index.baseRecords(matching: everyFile, reusing: LoadedBaseRecords())
        XCTAssertEqual(first.loadedRecords.rereadRecordCount, 3)
        let firstFullLoad = try await index.baseRecords(matching: everyFile)
        XCTAssertEqual(first.batch.records, firstFullLoad.records)

        let unchanged = try await index.baseRecords(matching: everyFile, reusing: first.loadedRecords)
        XCTAssertEqual(unchanged.loadedRecords.rereadRecordCount, 0)
        XCTAssertEqual(unchanged.batch.records, firstFullLoad.records)

        try write("---\nstatus: done\nrating: 5\n---\nNow longer text", to: "A.md")
        try FileManager.default.removeItem(at: vault.appendingPathComponent("C.md"))
        try write("---\nstatus: new\n---\n", to: "D.md")
        try await index.refresh(paths: [VaultPath("A.md"), VaultPath("C.md"), VaultPath("D.md")], root: vault)

        let afterChanges = try await index.baseRecords(matching: everyFile, reusing: unchanged.loadedRecords)
        XCTAssertEqual(afterChanges.loadedRecords.rereadRecordCount, 2, "Only the edited and the new file are read again.")
        let fullLoadAfterChanges = try await index.baseRecords(matching: everyFile)
        XCTAssertEqual(afterChanges.batch.records, fullLoadAfterChanges.records)
        XCTAssertEqual(afterChanges.batch.records.map(\.path.rawValue), ["A.md", "B.md", "D.md"])
        XCTAssertEqual(afterChanges.batch.records.first?.propertyEntry(named: "rating")?.node, .scalar(text: "5", isPlain: true))
    }

    func testReuseLoadsEveryFileAndReadsAgainWhenTheBaseKeepsOtherContents() async throws {
        for noteNumber in 0..<5 { try write("---\nstatus: open\nrating: \(noteNumber)\n---\n#tagged", to: "Note \(noteNumber).md") }
        _ = try await index.reconcile(root: vault)
        let fullLoad = try await index.baseRecords(matching: everyFile)
        let first = try await index.baseRecords(matching: everyFile, reusing: LoadedBaseRecords())
        let second = try await index.baseRecords(matching: everyFile, reusing: first.loadedRecords)
        for batch in [first.batch, second.batch] { XCTAssertEqual(batch.records, fullLoad.records) }
        XCTAssertEqual(fullLoad.records.count, 5)
        XCTAssertEqual(second.loadedRecords.rereadRecordCount, 0)
        let statusOnly = BaseRecordContents(baseSourceText: "filters: status == \"open\"\n", viewTypes: [.table])
        let compact = try await index.baseRecords(matching: everyFile, contents: statusOnly, reusing: second.loadedRecords)
        XCTAssertEqual(compact.loadedRecords.rereadRecordCount, 5, "Records holding other contents are read again.")
        XCTAssertEqual(compact.batch.records, fullLoad.records.map(statusOnly.compacted))
        XCTAssertEqual(compact.batch.records.first?.properties.map(\.key), ["status"])
        XCTAssertEqual(compact.batch.records.first?.tags, [])
    }

    // MARK: Files the filters left out

    /// One run of a base's first view, as the app makes it: the rows and what is held for the next run.
    private func run(_ baseText: String, reusing previousRecords: LoadedBaseRecords, now: Date = Date(timeIntervalSince1970: 1_780_000_000),
                     thisStatus: String = "open") async throws -> (rows: [String], loadedRecords: LoadedBaseRecords, propertyKeys: [String]) {
        let definition = try BaseDefinition.parse(baseText)
        let thisRecord = BaseFileRecord(path: try VaultPath("Dashboard.md"), size: 0, createdDate: now, modifiedDate: .distantPast,
                                        properties: [BaseFrontmatterEntry(key: "status", node: .scalar(text: thisStatus, isPlain: true))])
        let engine = BaseQueryEngine(definition: definition, environment: BaseEvaluationEnvironment(now: now), thisRecord: thisRecord,
                                     provider: index.baseRecordProvider)
        let filters = [definition.filters, definition.views[0].filters].compactMap { filter in filter }
        // Every file is a candidate: the filters alone decide.
        let (batch, loadedRecords) = try await index.baseRecords(matching: everyFile, reusing: previousRecords,
                                                                 conditions: BaseFilterConditions(filters: filters, engine: engine))
        let (result, filesLeftOut) = engine.runNamingFilesLeftOut(viewIndex: 0, records: batch.records)
        let keys = try await index.basePropertyKeys(of: batch, limit: 100)
        return (result.rows.map(\.path.rawValue).sorted(), loadedRecords.lettingGo(of: filesLeftOut), keys.sorted())
    }

    private func writeStatusNotes() async throws {
        try write("---\nstatus: open\n---\nSee [[B]]", to: "A.md")
        try write("---\nstatus: done\nrating: 3\n---\n", to: "B.md")
        try write("---\nstatus: done\n---\n", to: "C.md")
        _ = try await index.reconcile(root: vault)
    }

    private static func table(filter: String) -> String {
        "filters: '\(filter)'\nviews:\n  - type: table\n    name: Table\n    order: [file.name]\n"
    }

    func testAFileTheFiltersLeftOutIsHeldByItsRowAloneAndReadAgainOnceItChanges() async throws {
        try await writeStatusNotes()
        let base = Self.table(filter: "status == \"open\"")
        let first = try await run(base, reusing: LoadedBaseRecords())
        XCTAssertEqual(first.rows, ["A.md"])
        XCTAssertEqual(first.loadedRecords.recordCount, 1, "Only the row's record is held.")
        XCTAssertEqual(first.loadedRecords.leftOutCount, 2)
        XCTAssertTrue(first.loadedRecords.leftOut(try VaultPath("B.md")))

        let second = try await run(base, reusing: first.loadedRecords)
        XCTAssertEqual(second.rows, first.rows)
        XCTAssertEqual(second.loadedRecords.rereadRecordCount, 0)
        XCTAssertEqual(second.loadedRecords.leftOutCount, 2)
        XCTAssertEqual(second.propertyKeys, ["rating", "status"], "The view editor still offers the properties of the files left out.")

        try write("---\nstatus: open\n---\nNow open", to: "B.md")
        try await index.refresh(paths: [VaultPath("B.md")], root: vault)
        let third = try await run(base, reusing: second.loadedRecords)
        XCTAssertEqual(third.rows, ["A.md", "B.md"])
        XCTAssertEqual(third.loadedRecords.rereadRecordCount, 1)
        XCTAssertEqual(third.loadedRecords.leftOutCount, 1)
    }

    func testOtherFiltersAnotherDayAndAnotherThisLookAtEveryFileAgain() async throws {
        try await writeStatusNotes()
        let open = try await run(Self.table(filter: "status == \"open\""), reusing: LoadedBaseRecords())
        let done = try await run(Self.table(filter: "status == \"done\""), reusing: open.loadedRecords)
        XCTAssertEqual(done.rows, ["B.md", "C.md"])

        let today = Date(timeIntervalSince1970: 1_780_000_000), nextDay = today.addingTimeInterval(86_400)
        try write("---\ndue: \(ISO8601DateFormatter.string(from: nextDay, timeZone: .current, formatOptions: [.withFullDate]))\n---\n", to: "D.md")
        try await index.refresh(paths: [VaultPath("D.md")], root: vault)
        let dueToday = Self.table(filter: "date(due) == today()")
        let before = try await run(dueToday, reusing: LoadedBaseRecords(), now: today)
        XCTAssertFalse(before.rows.contains("D.md"))
        let after = try await run(dueToday, reusing: before.loadedRecords, now: nextDay)
        XCTAssertTrue(after.rows.contains("D.md"))

        let likeThis = Self.table(filter: "status == this.status")
        let sameAsOpen = try await run(likeThis, reusing: LoadedBaseRecords())
        XCTAssertEqual(sameAsOpen.rows, ["A.md"])
        XCTAssertEqual(sameAsOpen.loadedRecords.leftOutCount, 3)
        let sameAsDone = try await run(likeThis, reusing: sameAsOpen.loadedRecords, thisStatus: "done")
        XCTAssertEqual(sameAsDone.rows, ["B.md", "C.md"])
    }

    /// A run with no file left to look at reads no `this`, which the files left out before were judged by.
    func testABaseOfThisNoteThatMatchesNothingReadsNoFileAgain() async throws {
        try await writeStatusNotes()
        let likeThis = Self.table(filter: "status == this.status")
        var held = LoadedBaseRecords()
        for run in 1...4 {
            let outcome = try await self.run(likeThis, reusing: held, thisStatus: "archived")
            XCTAssertEqual(outcome.rows, [])
            XCTAssertEqual(outcome.loadedRecords.rereadRecordCount, run == 1 ? 3 : 0, "Run \(run)")
            XCTAssertEqual(outcome.loadedRecords.leftOutCount, 3, "Run \(run)")
            held = outcome.loadedRecords
        }
        let sameAsOpen = try await run(likeThis, reusing: held)
        XCTAssertEqual(sameAsOpen.rows, ["A.md"], "Another note as `this` still looks at every file.")
    }

    func testFiltersReadingOtherFilesOrTheClockKeepEveryRecord() async throws {
        try await writeStatusNotes()
        for filter in ["file.hasLink(\"B\")", "file(\"B.md\").properties.status == \"open\"", "file.mtime > now()", "file.backlinks.length > 5"] {
            let first = try await run(Self.table(filter: filter), reusing: LoadedBaseRecords())
            XCTAssertEqual(first.loadedRecords.leftOutCount, 0, filter)
            XCTAssertEqual(first.loadedRecords.recordCount, 3, filter)
            let second = try await run(Self.table(filter: filter), reusing: first.loadedRecords)
            XCTAssertEqual(second.loadedRecords.rereadRecordCount, 0, filter)
            XCTAssertEqual(second.rows, first.rows, filter)
        }
    }
}
