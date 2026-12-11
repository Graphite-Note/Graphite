/**
 * File: WorkspaceTemplateLibraryNotebookTests.swift
 * -------------------------------------------------
 * Layer: Tests
 * Description: Notebooks made from the Templates folder's paper and covers, from the library's New Notebook sheet and
 *              from inside a note.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 11/12/2026
 */

import XCTest
import CoreGraphics
import CoreText
import PDFKit
import ImageIO
import GraphiteCore
import GraphiteIndex
import GraphiteApple
@testable import GraphiteUI
import GraphiteTestSupport

/// A notebook made from the paper and covers of the vault's Templates folder, from the library's New Notebook sheet and
/// from inside a note.
@MainActor
final class WorkspaceTemplateLibraryNotebookTests: XCTestCase {
    private func makeWorkspace() async throws -> (WorkspaceModel, TemporaryVault) {
        let vault = try TemporaryVault.make(prefix: "TemplateNotebook", files: ["Note.md": "text"], for: self)
        let indexFolder = try TemporaryVault.make(prefix: "TemplateNotebookIndex", for: self).root
        let index = try VaultIndex(databaseURL: indexFolder.appendingPathComponent("index.sqlite"))
        _ = try await index.reconcile(root: vault.root)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: vault.root)
        workspace.store = VaultStore(root: vault.root)
        workspace.index = index
        workspace.hasCompletedIndexScan = true
        return (workspace, vault)
    }

    private func templateData() throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: output)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Weekly planner", attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 24, nil)]))
        context.textPosition = CGPoint(x: 72, y: 700)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    func testANotebookOfATemplateHasThatPageAsEveryPage() async throws {
        let (workspace, vault) = try await makeWorkspace()
        let planner = try await XCTUnwrap(workspace.store).saveTemplate(try templateData(), kind: .paper, group: "Planners", named: "Planner",
                                                                         fileExtension: TemplateLibraryLayout.pdfFileExtension)
        XCTAssertEqual(planner.rawValue, "Templates/Paper/Planners/Planner.pdf")
        var options = NewNotebookOptions(paperChoice: .dotted, paperStyle: PaperSpecification(), pageSize: .named(.a4, .portrait), pageCount: 4)
        options.choose(paperTemplate: planner)

        await workspace.createNotebook(named: "Week", options: options)

        XCTAssertNil(workspace.errorMessage)
        let document = try XCTUnwrap(PDFDocument(url: vault.location(of: "Week.pdf")))
        XCTAssertEqual(document.pageCount, 4)
        for pageIndex in 0..<4 { XCTAssertTrue(try XCTUnwrap(document.page(at: pageIndex)?.string).contains("Weekly planner")) }
    }

    func testANotebookOfABuiltInPaperIsUnchanged() async throws {
        let (workspace, vault) = try await makeWorkspace()
        let options = NewNotebookOptions(paperChoice: .squared, paperStyle: PaperSpecification(), pageSize: .named(.a4, .portrait), pageCount: 2)
        await workspace.createNotebook(named: "Squares", options: options)
        XCTAssertNil(workspace.errorMessage)
        XCTAssertEqual(PDFDocument(url: vault.location(of: "Squares.pdf"))?.pageCount, 2)
    }

    func testACoverTitledWithTheNotebooksNameIsTheFirstPage() async throws {
        let (workspace, vault) = try await makeWorkspace()
        var options = NewNotebookOptions(paperChoice: .squared, paperStyle: PaperSpecification(), pageSize: .named(.a4, .portrait), pageCount: 2)
        options.cover = .color(.green)
        await workspace.createNotebook(named: "Thermodynamics", options: options)
        XCTAssertNil(workspace.errorMessage)
        let document = try XCTUnwrap(PDFDocument(url: vault.location(of: "Thermodynamics.pdf")))
        XCTAssertEqual(document.pageCount, 3)
        XCTAssertTrue(try XCTUnwrap(document.page(at: 0)?.string).contains("Thermodynamics"), "The cover carries the notebook's name.")
    }

    func testATemplateThatIsGoneMakesNoNotebookAndSaysSo() async throws {
        let (workspace, vault) = try await makeWorkspace()
        var options = NewNotebookOptions(paperChoice: .dotted, paperStyle: PaperSpecification(), pageSize: .named(.a4, .portrait), pageCount: 2)
        options.choose(paperTemplate: try VaultPath("Templates/Paper/Deleted.pdf"))
        await workspace.createNotebook(named: "Week", options: options)
        XCTAssertNotNil(workspace.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.location(of: "Week.pdf").path))
    }

    /// A cover of the Templates folder is the first page, in the paper's size, as designed: the name is not written on it.
    func testACoverOfTheFolderIsTheFirstPageWithoutTheName() async throws {
        let (workspace, vault) = try await makeWorkspace()
        let cover = try await XCTUnwrap(workspace.store).saveTemplate(try templateData(), kind: .cover, group: "", named: "Planner cover",
                                                                       fileExtension: TemplateLibraryLayout.pdfFileExtension)
        var options = NewNotebookOptions(paperChoice: .squared, paperStyle: PaperSpecification(), pageSize: .named(.a5, .portrait), pageCount: 2)
        options.cover = .template(cover)
        await workspace.createNotebook(named: "Thermodynamics", options: options)
        XCTAssertNil(workspace.errorMessage)
        let document = try XCTUnwrap(PDFDocument(url: vault.location(of: "Thermodynamics.pdf")))
        XCTAssertEqual(document.pageCount, 3)
        XCTAssertTrue(try XCTUnwrap(document.page(at: 0)?.string).contains("Weekly planner"))
        XCTAssertFalse(try XCTUnwrap(document.page(at: 0)?.string).contains("Thermodynamics"))
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, document.page(at: 1)?.bounds(for: .mediaBox).size)
    }

    /// A picture put in `Templates/Paper` with the Finder is paper too: each page is the picture, in its shape.
    func testAPictureInThePaperFolderIsPaper() async throws {
        let (workspace, vault) = try await makeWorkspace()
        let pictureLocation = vault.location(of: "Templates/Paper/Grid.png")
        try FileManager.default.createDirectory(at: pictureLocation.deletingLastPathComponent(), withIntermediateDirectories: true)
        try pngData(width: 300, height: 600).write(to: pictureLocation)
        var options = NewNotebookOptions(paperChoice: .dotted, paperStyle: PaperSpecification(), pageSize: .named(.a4, .portrait), pageCount: 2)
        options.choose(paperTemplate: try VaultPath("Templates/Paper/Grid.png"))
        await workspace.createNotebook(named: "Grid notes", options: options)
        XCTAssertNil(workspace.errorMessage)
        let document = try XCTUnwrap(PDFDocument(url: vault.location(of: "Grid notes.pdf")))
        XCTAssertEqual(document.pageCount, 2)
        let size = try XCTUnwrap(document.page(at: 0)?.bounds(for: .mediaBox).size)
        XCTAssertEqual(size.height / size.width, 2, accuracy: 0.01, "The page has the picture's shape.")
    }

    private func pngData(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.9, green: 0.9, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let output = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return output as Data
    }
}
