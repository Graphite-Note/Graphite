/**
 * File: TemplateLibraryTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: Which file of the Templates folder is a cover, a paper or a note template, its group, and the order the
 *              library is listed in.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import XCTest
@testable import GraphiteCore

final class TemplateLibraryTests: XCTestCase {
    func testTheFolderOfAFileSaysItsKindAndGroup() {
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Covers/Linen.png")?.kind, .cover)
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Covers/Linen.png")?.group, "")
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "covers/School/Maths.pdf")?.kind, .cover, "Any capitals.")
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "covers/School/Maths.pdf")?.group, "School")
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Paper/Planners/Week.PDF")?.kind, .paper)
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Paper/Planners/Week.PDF")?.group, "Planners")
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Lecture.md")?.kind, .note)
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Courses/Lab.md")?.group, "Courses")
    }

    func testAPDFOrPictureOutsideCoversIsPaperAndOtherFilesAreNoTemplates() {
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Lab sheet.pdf")?.kind, .paper)
        XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Science/Grid.jpeg")?.group, "Science")
        XCTAssertNil(TemplateLibraryLayout.classify(relativePath: "Notes.txt"))
        XCTAssertNil(TemplateLibraryLayout.classify(relativePath: "Paper/.hidden.pdf"))
        XCTAssertNil(TemplateLibraryLayout.classify(relativePath: "Canvas.canvas"))
    }

    /// Every picture the app draws can be a cover or a paper, except SVG, whose drawing ImageIO does not read.
    func testEveryPictureKindButSVGIsATemplate() {
        for fileExtension in ["bmp", "avif", "tiff", "heif", "webp", "PNG"] {
            XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Covers/Sea.\(fileExtension)")?.kind, .cover, fileExtension)
            XCTAssertEqual(TemplateLibraryLayout.classify(relativePath: "Paper/Dots.\(fileExtension)")?.kind, .paper, fileExtension)
        }
        XCTAssertNil(TemplateLibraryLayout.classify(relativePath: "Covers/Sea.svg"))
    }

    func testTemplatesAreSavedIntoTheirKindsFolder() throws {
        let folder = try VaultPath("Templates")
        XCTAssertEqual(try TemplateLibraryLayout.directory(for: .cover, group: "", in: folder).rawValue, "Templates/Covers")
        XCTAssertEqual(try TemplateLibraryLayout.directory(for: .paper, group: "Planners", in: folder).rawValue, "Templates/Paper/Planners")
        XCTAssertEqual(try TemplateLibraryLayout.directory(for: .note, group: "Courses/Labs", in: folder).rawValue, "Templates/Courses/Labs")
    }

    func testAFolderIsAGroupOnlyForItsKind() {
        XCTAssertEqual(TemplateLibraryLayout.group(ofFolderAt: "Covers/School", for: .cover), "School")
        XCTAssertNil(TemplateLibraryLayout.group(ofFolderAt: "Covers", for: .cover), "The kind's folder is the top group.")
        XCTAssertNil(TemplateLibraryLayout.group(ofFolderAt: "Covers/School", for: .paper))
        XCTAssertNil(TemplateLibraryLayout.group(ofFolderAt: "Paper/Planners", for: .note))
        XCTAssertEqual(TemplateLibraryLayout.group(ofFolderAt: "Courses", for: .note), "Courses")
    }

    func testTheFolderIsObsidiansSettingOrTemplates() {
        XCTAssertEqual(TemplateLibraryLayout.folder(for: TemplateSettings()).rawValue, "Templates")
        var settings = TemplateSettings()
        settings.folder = "Meta/My templates"
        XCTAssertEqual(TemplateLibraryLayout.folder(for: settings).rawValue, "Meta/My templates")
    }

    /// Each kind lists its top templates first, then its groups by name, each group's templates by name as Files sorts
    /// them (numbers as people count).
    func testTheLibraryIsListedByGroupThenByName() throws {
        let folder = try VaultPath("Templates")
        func entry(_ path: String, _ kind: TemplateKind, _ group: String) throws -> TemplateLibraryEntry {
            TemplateLibraryEntry(path: try VaultPath("Templates/" + path), kind: kind, group: group)
        }
        let contents = TemplateLibraryContents(folder: folder, templates: [
            try entry("Paper/Planners/Week 10.pdf", .paper, "Planners"),
            try entry("Paper/Planners/Week 2.pdf", .paper, "Planners"),
            try entry("Paper/Cornell.pdf", .paper, ""),
            try entry("Paper/Art/Sketch.png", .paper, "Art"),
            try entry("Covers/Linen.png", .cover, ""),
        ], groupNames: [.paper: ["Planners", "Art", "Empty"]], isIncomplete: false)
        let paperGroups = contents.groups(of: .paper)
        XCTAssertEqual(paperGroups.map(\.name), ["", "Art", "Planners"], "An empty group shows no row.")
        XCTAssertEqual(paperGroups.map(\.title), [nil, "Art", "Planners"])
        XCTAssertEqual(paperGroups[2].templates.map(\.name), ["Week 2", "Week 10"])
        XCTAssertEqual(contents.templates(of: .cover).map(\.name), ["Linen"])
        XCTAssertTrue(contents.templates(of: .cover)[0].isPicture)
        XCTAssertEqual(contents.template(at: try VaultPath("Templates/Paper/Cornell.pdf"))?.kind, .paper)
    }

    func testANestedGroupIsTitledWithItsFolders() {
        XCTAssertEqual(TemplateGroup(kind: .paper, name: "School/Maths", templates: []).title, "School › Maths")
    }
}
