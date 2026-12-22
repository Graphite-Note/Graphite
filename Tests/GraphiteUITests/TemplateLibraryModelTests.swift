/**
 * File: TemplateLibraryModelTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: A window's Templates folder: listing, saving a chosen page into a group, renaming, moving and deleting,
 *              the pictures of the tiles, the move of My Templates, and a page chosen of a PDF or a picture.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import XCTest
import CoreGraphics
import CoreText
import GraphiteCore
import GraphiteApple
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class TemplateLibraryModelTests: XCTestCase {
    private func textPDF(_ pageTexts: [String]) throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let consumer = try XCTUnwrap(CGDataConsumer(data: output))
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        for text in pageTexts {
            context.beginPDFPage(nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 24, nil)]))
            context.textPosition = CGPoint(x: 72, y: 700)
            CTLineDraw(line, context)
            context.endPDFPage()
        }
        context.closePDF()
        return output as Data
    }

    private func makeModel(files: [String: String] = [:]) throws -> (TemplateLibraryModel, TemporaryVault) {
        let vault = try TemporaryVault.make(prefix: "TemplateLibraryModel", files: files, for: self)
        let model = TemplateLibraryModel()
        model.use(TemplateLibraryModel.Source(vaultIdentifier: UUID(), store: VaultStore(root: vault.root)) { .permanent })
        return (model, vault)
    }

    private func add(_ pdf: Data, pageIndex: Int = 0, as kind: TemplateKind = .paper, group: String = "", named name: String,
                     to model: TemplateLibraryModel) async throws {
        let draft = try await MyTemplateDraft.make(from: pdf, sourceName: "Source")
        draft.selectPage(pageIndex)
        model.add(draft, as: kind, group: group, named: name)
    }

    private func paperPaths(_ model: TemplateLibraryModel) -> [String] { model.templates(of: .paper).map(\.path.rawValue) }

    func testAChosenPageIsKeptInItsGroupAndListed() async throws {
        let (model, vault) = try makeModel()
        try await add(try textPDF(["One", "Two"]), pageIndex: 1, group: "Planners", named: "Lecture grid", to: model)
        await model.waitForChanges()
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Planners/Lecture grid.pdf"])
        XCTAssertEqual(model.groups(of: .paper).map(\.title), ["Planners"])
        XCTAssertEqual(PDFPageCount.of(vault.location(of: "Templates/Paper/Planners/Lecture grid.pdf")), 1, "Only the chosen page is kept.")
        XCTAssertNil(model.failure)
    }

    /// A vault whose folder was moved or renamed opens again under the same identifier: the templates are read there, and
    /// new ones go there, not to the place the folder left.
    func testTheTemplatesAreReadWhereTheVaultsFolderIsAfterItMoved() async throws {
        let identifier = UUID()
        let formerPlace = try TemporaryVault.make(prefix: "TemplateLibraryFormerPlace", files: ["Templates/Before.md": "# Before"], for: self)
        let newPlace = try TemporaryVault.make(prefix: "TemplateLibraryNewPlace", files: ["Templates/After.md": "# After"], for: self)
        let model = TemplateLibraryModel()
        model.use(TemplateLibraryModel.Source(vaultIdentifier: identifier, store: VaultStore(root: formerPlace.root)) { .permanent })
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .note).map(\.name), ["Before"])

        model.use(TemplateLibraryModel.Source(vaultIdentifier: identifier, store: VaultStore(root: newPlace.root)) { .permanent })
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .note).map(\.name), ["After"])
        _ = await model.save(Data("# Lab".utf8), as: .note, group: "", named: "Lab")
        XCTAssertTrue(FileManager.default.fileExists(atPath: newPlace.location(of: "Templates/Lab.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: formerPlace.location(of: "Templates/Lab.md").path))
    }

    func testACoverIsKeptInTheCoversFolder() async throws {
        let (model, vault) = try makeModel()
        try await add(try textPDF(["Cover"]), as: .cover, named: "Linen", to: model)
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .cover).map(\.name), ["Linen"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: vault.location(of: "Templates/Covers/Linen.pdf").path))
    }

    func testChangesHappenInTheOrderAsked() async throws {
        let (model, _) = try makeModel()
        let pdf = try textPDF(["Page"])
        try await add(pdf, named: "C", to: model)
        try await add(pdf, named: "A", to: model)
        try await add(pdf, named: "B", to: model)
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .paper).map(\.name), ["A", "B", "C"], "Listed by name, not in the order kept.")
        let template = try XCTUnwrap(model.templates(of: .paper).first)
        model.move(template, toGroup: "Old")
        await model.waitForChanges()
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/B.pdf", "Templates/Paper/C.pdf", "Templates/Paper/Old/A.pdf"])
    }

    func testRenamingAndDeleting() async throws {
        let (model, vault) = try makeModel()
        let pdf = try textPDF(["Page"])
        try await add(pdf, named: "A", to: model)
        try await add(pdf, named: "B", to: model)
        await model.waitForChanges()
        model.rename(try XCTUnwrap(model.templates(of: .paper).first), to: "Weekly")
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .paper).map(\.name), ["B", "Weekly"])
        model.delete(try XCTUnwrap(model.templates(of: .paper).first))
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .paper).map(\.name), ["Weekly"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "Templates/Paper/B.pdf").path))
    }

    func testANoteTemplateIsSavedAndAGroupMade() async throws {
        let (model, vault) = try makeModel()
        let group = await model.createGroup(named: "Courses", for: .note)
        XCTAssertEqual(group, "Courses")
        XCTAssertEqual(model.groupNames(of: .note), ["", "Courses"])
        let saved = await model.save(Data("# {{title}}".utf8), as: .note, group: "Courses", named: "Lab")
        XCTAssertEqual(saved?.rawValue, "Templates/Courses/Lab.md")
        XCTAssertEqual(try String(contentsOf: vault.location(of: "Templates/Courses/Lab.md"), encoding: .utf8), "# {{title}}")
        XCTAssertEqual(model.templates(of: .note).map(\.name), ["Lab"])
    }

    func testAPictureIsDrawnForATileAndGivenBackWhenTheSheetCloses() async throws {
        let (model, _) = try makeModel()
        try await add(try textPDF(["Page"]), named: "A", to: model)
        await model.waitForChanges()
        let template = try XCTUnwrap(model.templates(of: .paper).first)
        model.requestPreview(of: template)
        try await waitUntil { model.previews[template.path] != nil }
        XCTAssertEqual(model.previews[template.path]?.pageSize, CGSize(width: 595, height: 842))
        model.forgetPreviews()
        XCTAssertTrue(model.previews.isEmpty)
    }

    func testNoMorePicturesAreKeptThanTheBudget() async throws {
        let (model, vault) = try makeModel()
        let pdf = try textPDF(["Page"])
        for number in 0..<(TemplateLibraryModel.maximumPreviewCount + 5) { try vault.writeFile("Templates/Paper/T\(number).pdf", data: pdf) }
        model.refresh()
        await model.waitForChanges()
        for template in model.templates(of: .paper) { model.requestPreview(of: template) }
        try await waitUntil { model.previews.count == TemplateLibraryModel.maximumPreviewCount }
        XCTAssertLessThanOrEqual(model.previews.count, TemplateLibraryModel.maximumPreviewCount)
    }

    /// Opening a vault moves My Templates' paper into the Templates folder once, and lists it there.
    func testMyTemplatesAreMovedWhenTheVaultOpens() async throws {
        let vault = try TemporaryVault.make(prefix: "TemplateLibraryModel", files: [
            ".obsidian/graphite-templates/templates.json": #"{"hidden": ["Old.pdf"]}"#,
        ], for: self)
        try vault.writeFile(".obsidian/graphite-templates/Grid.pdf", data: try textPDF(["Grid"]))
        try vault.writeFile(".obsidian/graphite-templates/Old.pdf", data: try textPDF(["Old"]))
        let model = TemplateLibraryModel()
        model.use(TemplateLibraryModel.Source(vaultIdentifier: UUID(), store: VaultStore(root: vault.root)) { .permanent })
        await model.waitForChanges()
        XCTAssertNil(model.failure)
        XCTAssertEqual(paperPaths(model), ["Templates/Paper/Grid.pdf", "Templates/Paper/Hidden/Old.pdf"])
    }

    func testAnotherVaultStartsWithItsOwnTemplates() async throws {
        let (model, _) = try makeModel()
        try await add(try textPDF(["Page"]), named: "A", to: model)
        await model.waitForChanges()
        XCTAssertEqual(model.templates(of: .paper).count, 1)
        let other = try TemporaryVault.make(prefix: "OtherVault", for: self)
        model.use(TemplateLibraryModel.Source(vaultIdentifier: UUID(), store: VaultStore(root: other.root)) { .permanent })
        XCTAssertTrue(model.templates(of: .paper).isEmpty)
        await model.waitForChanges()
        XCTAssertTrue(model.isListed)
        XCTAssertTrue(model.templates(of: .paper).isEmpty)
    }

    func testADraftOfAPDFOffersItsPagesAndNamesThemByNumber() async throws {
        let draft = try await MyTemplateDraft.make(from: try textPDF(["One", "Two", "Three"]), sourceName: "Slides")
        XCTAssertEqual(draft.kind, .pdf(pageCount: 3))
        XCTAssertEqual(draft.name, "Slides page 1")
        draft.selectPage(2)
        XCTAssertEqual(draft.name, "Slides page 3")
        draft.rename(to: "Mine")
        draft.selectPage(1)
        XCTAssertEqual(draft.name, "Mine", "A name the person typed is kept when another page is chosen.")
        draft.selectPage(7)
        XCTAssertEqual(draft.selectedPageIndex, 1, "A page that is not there is not chosen.")
    }

    /// Scrolling on through a long PDF emptied the large picture of the page already chosen.
    func testTheChosenPageKeepsItsPictureWhileTheOthersAreScrolled() async throws {
        let lastPage = MyTemplateDraft.maximumPagePreviewCount + 1
        let draft = try await MyTemplateDraft.make(from: try textPDF((0...lastPage).map { page in "Page \(page)" }), sourceName: "Slides")
        for page in 0...lastPage { await draft.drawPagePreview(of: page) }
        XCTAssertNotNil(draft.pagePreviews[draft.selectedPageIndex])
        XCTAssertNotNil(draft.pagePreviews[lastPage])
        XCTAssertEqual(draft.pagePreviews.count, MyTemplateDraft.maximumPagePreviewCount)
    }

    func testADraftOfAFileThatIsNeitherAPDFNorAPictureIsRefused() async throws {
        do {
            _ = try await MyTemplateDraft.make(from: Data("just words".utf8), sourceName: "Notes")
            XCTFail("Text is not paper.")
        } catch {
            XCTAssertEqual(error as? MyTemplateDraftError, .unsupported)
        }
    }

    func testADraftOfAOnePagePDFKeepsTheFilesName() async throws {
        let draft = try await MyTemplateDraft.make(from: try textPDF(["Only"]), sourceName: "Planner")
        XCTAssertEqual(draft.name, "Planner")
        XCTAssertEqual(draft.pageCount, 1)
    }
}

/// How many pages a PDF file has, for the tests above.
private enum PDFPageCount {
    static func of(_ location: URL) -> Int {
        CGPDFDocument(location as CFURL)?.numberOfPages ?? 0
    }
}
