/**
 * File: TemplatePickerGroupingTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Insert Template and New Note from Template list the note templates by the folder they are in.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI

final class TemplatePickerGroupingTests: XCTestCase {
    func testTheFoldersOwnTemplatesComeFirstThenEachGroupByName() throws {
        let templates = try ["Templates/Zoo.md", "Templates/Courses/Lab 10.md", "Templates/Courses/Lab 2.md", "Templates/Art/Sketch.md",
                             "Templates/Daily note.md", "Templates/Courses/Labs/Report.md"].map { path in try VaultPath(path) }
        let grouped = TemplatePicker.groupedByFolder(templates, in: "Templates")
        XCTAssertEqual(grouped.map(\.path.stem), ["Daily note", "Zoo", "Sketch", "Lab 2", "Lab 10", "Report"])
        XCTAssertEqual(grouped.map(\.group), [nil, nil, "Art", "Courses", "Courses", "Courses › Labs"])
    }

    func testAVaultWideFolderKeepsTheWholePath() throws {
        let grouped = TemplatePicker.groupedByFolder([try VaultPath("Meta/Note.md")], in: "")
        XCTAssertEqual(grouped.first?.group, "Meta")
    }

    func testTheFoldersOwnTemplatesGetTheFoldersNameWhenThereAreGroups() throws {
        let templates = try ["Templates/Recipe.md", "Templates/Courses/Lab.md"].map { path in try VaultPath(path) }
        XCTAssertEqual(TemplatePicker.sectioned(templates, in: "Templates").map { $0.section }, ["Templates", "Courses"])
        let nested = try ["Meta/Notes Templates/Recipe.md", "Meta/Notes Templates/Courses/Lab.md"].map { path in try VaultPath(path) }
        XCTAssertEqual(TemplatePicker.sectioned(nested, in: "Meta/Notes Templates").map { $0.section }, ["Notes Templates", "Courses"],
                       "A nested folder is named by its last part.")
    }

    func testAListWithoutGroupsHasNoHeading() throws {
        let templates = try ["Templates/Recipe.md", "Templates/Weekly.md"].map { path in try VaultPath(path) }
        XCTAssertEqual(TemplatePicker.sectioned(templates, in: "Templates").map { $0.section }, [nil, nil])
    }
}
