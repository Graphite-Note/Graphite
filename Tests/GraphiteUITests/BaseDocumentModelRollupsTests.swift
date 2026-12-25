/**
 * File: BaseDocumentModelRollupsTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Saving a rollup and the New Note settings into a .base file on disk, and the rollup's values in the
 *              base's rows.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 23/12/2026
 */

import XCTest
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class BaseDocumentModelRollupsTests: XCTestCase {
    private var vault: URL!
    private var index: VaultIndex!
    private var store: VaultStore!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "BaseRollupsVault", files: [
            "Courses/VLSI 3.md": "---\ntype: course\n---\n",
            "Assignments/Lab 1.md": "---\ncourse:\n  - \"[[VLSI 3]]\"\ndone: true\n---\n",
            "Assignments/Lab 2.md": "---\ncourse: \"[[VLSI 3]]\"\ndone: false\n---\n",
            "Notes/Mention.md": "See [[VLSI 3]].\n",
            "Courses.base": "# Courses\nfilters: type == \"course\"\nviews:\n  - type: table\n    name: Courses\n",
        ], for: self).root
        let indexFolder = try TemporaryVault.make(prefix: "BaseRollupsIndex", for: self).root
        index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        store = VaultStore(root: vault)
        _ = try await index.reconcile(root: vault)
    }

    private func loadedModel() async throws -> BaseDocumentModel {
        let path = try VaultPath("Courses.base")
        let model = BaseDocumentModel(source: .file(path), contextPath: path, store: store, index: index)
        await model.reload()
        XCTAssertNil(model.loadErrorMessage)
        return model
    }

    func testARollupOverNotesLinkingHereWritesTheRelationOnceAndShowsItsValues() async throws {
        let model = try await loadedModel()
        let draft = BaseRollupDraft(name: "done", relation: .linkingHere(property: "course"), property: "done", calculation: .countChecked)
        let saved = await model.addRollup(draft)
        XCTAssertTrue(saved)
        let count = BaseRollupDraft(name: "assignments", relation: .linkingHere(property: "course"), property: "", calculation: .count)
        let savedCount = await model.addRollup(count)
        XCTAssertTrue(savedCount)

        let text = try String(contentsOf: vault.appendingPathComponent("Courses.base"), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("# Courses\n"))
        let definition = try BaseDefinition.parse(text)
        XCTAssertEqual(definition.formulas.map(\.name), ["course backlinks", "done", "assignments"])
        XCTAssertEqual(definition.views.first?.order, [.file("name"), .formula("done"), .formula("assignments")])

        let row = try XCTUnwrap(model.result?.rows.first)
        let columns = model.result?.columns.map(\.property) ?? []
        let doneCell = columns.firstIndex(of: .formula("done")).map { column in row.cells[column] }
        let countCell = columns.firstIndex(of: .formula("assignments")).map { column in row.cells[column] }
        XCTAssertEqual(doneCell, .value(.number(1)))
        XCTAssertEqual(countCell, .value(.number(2)))
    }

    /// `.obsidian/types.json` is no note: an open base read and edited its cells in the property's old type until a note
    /// was saved.
    func testAPropertyGivenAnotherTypeIsShownInItInAnOpenBase() async throws {
        let yaml = "filters: file.name == \"Lab 1\"\nviews:\n  - type: table\n    order:\n      - code\n"
        try "---\ncode: 7\n---\n".write(to: vault.appendingPathComponent("Assignments/Lab 1.md"), atomically: true, encoding: .utf8)
        try await index.refresh(paths: [try VaultPath("Assignments/Lab 1.md")], root: vault)
        let model = BaseDocumentModel(source: .inline(yaml), contextPath: try VaultPath("Notes/Mention.md"), store: store, index: index)
        await model.followPropertyTypes(to: 0)
        await model.followVaultChange(to: 1, change: nil)
        XCTAssertEqual(model.result?.rows.first?.cells, [.value(.number(7))])

        try await store.setPropertyType(.text, forKey: "code")
        await model.followPropertyTypes(to: 1)

        XCTAssertEqual(model.declaredTypes["code"], .text)
        XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("7"))])
    }

    /// A base of today's tasks left open overnight went on showing the day before's, also after a note was saved.
    func testABaseThatAsksForTodayRunsAgainOnceTheDayHasChanged() async throws {
        let yaml = "filters: type == \"course\"\nformulas:\n  day: today().format(\"YYYY-MM-DD\")\nviews:\n  - type: table\n    order:\n      - formula.day\n"
        let model = BaseDocumentModel(source: .inline(yaml), contextPath: try VaultPath("Notes/Mention.md"), store: store, index: index)
        let evening = try XCTUnwrap(CalendarDay(year: 2026, month: 12, day: 21).startDate(in: BaseDateFormatting.displayCalendar))
        model.currentDate = { evening }
        await model.followVaultChange(to: 1, change: nil)
        XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("2026-12-21"))])

        let nextMorning = try XCTUnwrap(CalendarDay(year: 2026, month: 12, day: 22).startDate(in: BaseDateFormatting.displayCalendar))
        model.currentDate = { nextMorning }
        await model.followDay()
        XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("2026-12-22"))])

        let morningAfter = try XCTUnwrap(CalendarDay(year: 2026, month: 12, day: 23).startDate(in: BaseDateFormatting.displayCalendar))
        model.currentDate = { morningAfter }
        let savedNote = try VaultPath("Notes/Mention.md")
        await model.followVaultChange(to: 2, change: BaseContentChange(version: 2, paths: [savedNote]))
        XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("2026-12-23"))])
    }

    func testTheNewNoteSettingsAreWrittenAsObsidiansKeys() async throws {
        let model = try await loadedModel()
        let saved = await model.setNewItemSettings(folder: "Courses", template: "Templates/Course.md")
        XCTAssertTrue(saved)
        XCTAssertEqual(model.definition?.newItemFolder, "Courses")
        XCTAssertEqual(model.definition?.newItemTemplate, "Templates/Course.md")
    }

    /// A course's rollup reads its assignments, which are not rows of the base: a saved assignment runs the base again
    /// rather than counting as a change the base cannot show.
    func testARollupRunsAgainWhenANoteItReadsIsSaved() async throws {
        let model = try await loadedModel()
        let saved = await model.addRollup(BaseRollupDraft(name: "done", relation: .linkingHere(property: "course"), property: "done",
                                                          calculation: .countChecked))
        XCTAssertTrue(saved)
        await model.followVaultChange(to: 1, change: nil)
        let doneColumn = try XCTUnwrap(model.result?.columns.firstIndex { column in column.property == .formula("done") })
        XCTAssertEqual(model.result?.rows.first?.cells[doneColumn], .value(.number(1)))

        try "---\ncourse: \"[[VLSI 3]]\"\ndone: true\n---\n".write(to: vault.appendingPathComponent("Assignments/Lab 2.md"), atomically: true, encoding: .utf8)
        let lab = try VaultPath("Assignments/Lab 2.md")
        try await index.refresh(paths: [lab], root: vault)
        await model.followVaultChange(to: 2, change: BaseContentChange(version: 2, paths: [lab]))
        XCTAssertEqual(model.result?.rows.first?.cells[doneColumn], .value(.number(2)))
    }

    /// HUNT-571: a property of a linked note (`course.room`) and a named note's (`file("VLSI 3")`) come from a note that is
    /// no row, whose save runs the base again too.
    func testABaseReadingALinkedNotesPropertyRunsAgainWhenThatNoteIsSaved() async throws {
        for formula in ["course.room", "file(\"VLSI 3\").room"] {
            try "---\ntype: course\nroom: A1\n---\n".write(to: vault.appendingPathComponent("Courses/VLSI 3.md"), atomically: true, encoding: .utf8)
            let coursePath = try VaultPath("Courses/VLSI 3.md")
            try await index.refresh(paths: [coursePath], root: vault)
            let yaml = "filters: file.name == \"Lab 2\"\nformulas:\n  room: '\(formula)'\nviews:\n  - type: table\n    name: Labs\n    order:\n      - formula.room\n"
            let model = BaseDocumentModel(source: .inline(yaml), contextPath: try VaultPath("Notes/Mention.md"), store: store, index: index)
            await model.followVaultChange(to: 1, change: nil)
            XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("A1"))], formula)

            try "---\ntype: course\nroom: B27\n---\n".write(to: vault.appendingPathComponent("Courses/VLSI 3.md"), atomically: true, encoding: .utf8)
            try await index.refresh(paths: [coursePath], root: vault)
            await model.followVaultChange(to: 2, change: BaseContentChange(version: 2, paths: [coursePath]))
            XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("B27"))], formula)
        }
    }

    /// HUNT-1482: names count whatever their capitals, so a base that writes `File.size` or `Today()` is worked out again
    /// when a note is saved or the day changes, as one that writes them Obsidian's way.
    func testABaseThatWritesNamesWithOtherCapitalsRunsAgainToo() async throws {
        let coursePath = try VaultPath("Courses/VLSI 3.md"), notePath = try VaultPath("Notes/Mention.md")
        func model(showing formula: String) -> BaseDocumentModel {
            let yaml = "filters: type == \"course\"\nformulas:\n  shown: '\(formula)'\nviews:\n  - type: table\n    order:\n      - formula.shown\n"
            return BaseDocumentModel(source: .inline(yaml), contextPath: notePath, store: store, index: index)
        }
        func saveCourse(_ text: String) async throws {
            try text.write(to: vault.appendingPathComponent(coursePath.rawValue), atomically: true, encoding: .utf8)
            try await index.refresh(paths: [coursePath], root: vault)
        }
        let courseText = "---\ntype: course\n---\n", longerText = courseText + "A line more.\n"
        for formula in ["file.size", "File.size", "file.Size"] {
            try await saveCourse(courseText)
            let model = model(showing: formula)
            await model.followVaultChange(to: 1, change: nil)
            XCTAssertEqual(model.result?.rows.first?.cells, [.value(.number(Double(courseText.utf8.count)))], formula)

            try await saveCourse(longerText)
            await model.followVaultChange(to: 2, change: BaseContentChange(version: 2, paths: [coursePath]))
            XCTAssertEqual(model.result?.rows.first?.cells, [.value(.number(Double(longerText.utf8.count)))], formula)
        }

        let calendar = BaseDateFormatting.displayCalendar
        let evening = try XCTUnwrap(CalendarDay(year: 2026, month: 12, day: 21).startDate(in: calendar))
        let nextMorning = try XCTUnwrap(CalendarDay(year: 2026, month: 12, day: 22).startDate(in: calendar))
        for formula in ["Today().format(\"YYYY-MM-DD\")", "NOW().format(\"YYYY-MM-DD\")"] {
            let model = model(showing: formula)
            model.currentDate = { evening }
            await model.reload()
            XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("2026-12-21"))], formula)
            model.currentDate = { nextMorning }
            await model.followDay()
            XCTAssertEqual(model.result?.rows.first?.cells, [.value(.string("2026-12-22"))], formula)
        }
    }

    /// HUNT-578: the rows' own properties do not include every property of the vault, so one chosen for the notes linking
    /// here is let go when the picker offers the rows' only.
    func testARollupKeepsItsPropertyOnlyWhileThePickerOffersIt() {
        XCTAssertEqual(BaseRollupBuilderSheet.propertyKept("course", offeredNames: ["room", "type"]), "")
        XCTAssertEqual(BaseRollupBuilderSheet.propertyKept("course", offeredNames: ["course", "type"]), "course")
        XCTAssertEqual(BaseRollupBuilderSheet.propertyKept("", offeredNames: ["course"]), "")
    }
}
