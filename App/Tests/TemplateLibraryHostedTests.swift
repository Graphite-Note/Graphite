/**
 * File: TemplateLibraryHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The Templates folder on the simulator: the New Notebook sheet's covers and paper by group, a choice made
 *              by VoiceOver's activation, and Change Template of every page of an open PDF with ink, undone and redone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 11/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteCore
import GraphiteApple
@testable import GraphiteUI

@MainActor
final class TemplateLibraryHostedTests: SettingsHostedTestCase {
    private func pagePDF(_ text: String) throws -> Data {
        let output = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try XCTUnwrap(CGContext(consumer: try XCTUnwrap(CGDataConsumer(data: output)), mediaBox: &box, nil))
        context.beginPDFPage(nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 24)]))
        context.textPosition = CGPoint(x: 72, y: 421)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    private func listedModel(in root: URL) async throws -> TemplateLibraryModel {
        let model = TemplateLibraryModel()
        // Nothing here changes a template's file.
        let fileChanges = TemplateFileChanges(move: { _, _, _ in nil }, answer: { _, _, _ in nil }, delete: { _ in nil },
                                              askInWindow: { _ in }, tellInWindow: { _ in })
        model.use(TemplateLibraryModel.Source(vaultIdentifier: UUID(), store: VaultStore(root: root), fileChanges: fileChanges))
        await model.waitForChanges()
        XCTAssertTrue(model.isListed)
        return model
    }

    /// The sheet lists the folder's covers and paper under their groups' names, and a cover chosen by VoiceOver is the
    /// one its tile shows.
    func testTheSheetShowsCoversAndPaperByGroupAndChoosesOne() async throws {
        let vault = try TemporaryVault.make(prefix: "TemplateLibraryHosted", for: self)
        for path in ["Templates/Covers/School/Maths.pdf", "Templates/Covers/Linen.pdf", "Templates/Paper/Cornell.pdf", "Templates/Paper/Planners/Week.pdf"] {
            try vault.writeFile(path, data: try pagePDF((path as NSString).lastPathComponent))
        }
        let model = try await listedModel(in: vault.root)
        var chosenCover: VaultPath?
        let controller = try host(ScrollView {
            VStack(spacing: 24) {
                NotebookTemplateLibrarySection(kind: .cover, model: model, chosenPath: nil, choose: { template in chosenCover = template.path },
                                               chosenTemplateLeft: {})
                NotebookTemplateLibrarySection(kind: .paper, model: model, chosenPath: nil, choose: { _ in }, chosenTemplateLeft: {})
            }
            .padding()
        })
        for label in ["School", "Planners", "Linen", "Cornell", "Week"] {
            _ = try await element(in: controller, label) { object in object.accessibilityLabel == label }
        }
        let maths = try await element(in: controller, "Maths") { object in object.accessibilityLabel == "Maths" }
        await follow(maths)
        try await waitUntil("The cover is chosen") { chosenCover != nil }
        XCTAssertEqual(chosenCover?.rawValue, "Templates/Covers/School/Maths.pdf")
        try await waitUntil("Pictures are drawn for the tiles") { model.previews.count >= 2 }
    }

    /// Change Template puts every page on other paper in another size keeping their ink, as one step that Undo and Redo
    /// take back and forth; a page smaller than its writing grows to hold it.
    func testChangeTemplateKeepsTheInkAndIsOneUndoStep() async throws {
        let location = try TemporaryVault.make(prefix: "ChangeTemplate", for: self).root.appendingPathComponent("Notebook.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 2).write(to: location)
        let session = try await PDFSession.open(location)
        let a4Height = try XCTUnwrap(session.document.page(at: 0)).bounds(for: .cropBox).height
        let stroke = PortableInkStroke(name: "ink-1", segments: [[CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 140)]], width: 3,
                                       red: 0, green: 0, blue: 0, alpha: 1, outline: nil)
        try session.apply(.updateInk(PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: [stroke],
                                                  editableRecord: nil)))
        func shownPage(_ pageIndex: Int) throws -> PDFPage { try XCTUnwrap(session.document.page(at: pageIndex)) }
        func inkPlace(on page: PDFPage) throws -> CGPoint {
            let ink = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Ink" }, "The ink stays on the page.")
            let box = page.bounds(for: .cropBox)
            return CGPoint(x: ink.bounds.minX - box.minX, y: box.maxY - ink.bounds.maxY)
        }
        let inkPlaceBefore = try inkPlace(on: try shownPage(0))
        let linedPaper = try pagePDF("Lined paper")
        let a5Landscape = NotebookPageSize.a5.pointSize(in: .landscape)

        let grownIndices = try await session.changePaper(ofPages: [0, 1], actionName: "Change Template") { pageData in
            try PDFPaperChange.pageData(changingPaperOf: pageData, to: a5Landscape) { _ in linedPaper }
        }

        XCTAssertEqual(session.document.pageCount, 2)
        XCTAssertEqual(grownIndices, [0], "The written page grows to hold its ink; the empty one takes the size asked.")
        XCTAssertEqual(try shownPage(1).bounds(for: .cropBox).size, a5Landscape)
        XCTAssertEqual(try shownPage(0).bounds(for: .cropBox).width, a5Landscape.width, accuracy: 0.5, "The ink fits A5's width.")
        XCTAssertGreaterThan(try shownPage(0).bounds(for: .cropBox).height, a5Landscape.height, "Grown down to the ink's foot.")
        XCTAssertTrue(try shownPage(0).string?.contains("Lined paper") == true)
        XCTAssertTrue(try shownPage(1).string?.contains("Lined paper") == true)
        let inkPlaceAfter = try inkPlace(on: try shownPage(0))
        XCTAssertEqual(inkPlaceAfter.x, inkPlaceBefore.x, accuracy: 0.5)
        XCTAssertEqual(inkPlaceAfter.y, inkPlaceBefore.y, accuracy: 0.5, "The ink is as far from the top as before.")
        XCTAssertEqual(session.undoManager.undoActionName, "Change Template")
        session.undoManager.undo()
        XCTAssertFalse(try shownPage(0).string?.contains("Lined paper") == true, "Undo puts the old paper back.")
        XCTAssertFalse(try shownPage(1).string?.contains("Lined paper") == true, "One step changes both pages back.")
        XCTAssertEqual(try shownPage(1).bounds(for: .cropBox).height, a4Height, accuracy: 0.5)
        XCTAssertEqual(try inkPlace(on: try shownPage(0)).y, inkPlaceBefore.y, accuracy: 0.5)
        session.undoManager.redo()
        XCTAssertTrue(try shownPage(0).string?.contains("Lined paper") == true)
        XCTAssertEqual(try shownPage(1).bounds(for: .cropBox).size, a5Landscape)
        XCTAssertEqual(session.document.pageCount, 2)
    }
}
#endif
