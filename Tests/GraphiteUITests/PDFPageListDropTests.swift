/**
 * File: PDFPageListDropTests.swift
 * --------------------------------
 * Layer: Tests
 * Description: A PDF dropped onto the page list of a PDF's sidebar: where its pages go and where the line is drawn,
 *              which dragged items may carry a PDF, reading them, and inserting their pages as one undo step that a
 *              protected PDF refuses.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 31/12/2026
 */

import XCTest
import PDFKit
import UniformTypeIdentifiers
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

@MainActor
final class PDFPageListDropTests: XCTestCase {
    /// Three rows of a list, 216 points tall with 14 between them, from 8 below the list's top.
    private let rowFrames: [Int: CGRect] = [
        0: CGRect(x: 0, y: 8, width: 210, height: 216),
        1: CGRect(x: 0, y: 238, width: 210, height: 216),
        2: CGRect(x: 0, y: 468, width: 210, height: 216),
    ]

    // MARK: Where the pages go

    func testTheDropGoesBeforeTheFirstRowWhoseMiddleIsBelowThePointer() {
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 0, rowFrames: rowFrames, pageCount: 3), 0, "above the first page")
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 100, rowFrames: rowFrames, pageCount: 3), 0, "on the top half of the first page")
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 200, rowFrames: rowFrames, pageCount: 3), 1, "on its bottom half")
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 231, rowFrames: rowFrames, pageCount: 3), 1, "between the first two")
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 580, rowFrames: rowFrames, pageCount: 3), 3, "on the last page's bottom half")
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 900, rowFrames: rowFrames, pageCount: 3), 3, "in the empty space below the last page")
    }

    func testRowsTheLazyListHasNotLaidOutAreLeftOut() {
        // Scrolled to the end of a 40-page PDF: only the last rows are laid out.
        let laidOut: [Int: CGRect] = [38: CGRect(x: 0, y: 8_748, width: 210, height: 216), 39: CGRect(x: 0, y: 8_978, width: 210, height: 216)]
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 8_800, rowFrames: laidOut, pageCount: 40), 38)
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 9_000, rowFrames: laidOut, pageCount: 40), 39)
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 9_300, rowFrames: laidOut, pageCount: 40), 40)
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 50, rowFrames: [:], pageCount: 40), 40, "no row laid out: after the last page")
    }

    func testARowOfAPageNoLongerThereIsLeftOut() {
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 600, rowFrames: rowFrames, pageCount: 2), 2)
        XCTAssertEqual(PDFPageListInsertion.insertionIndex(atY: 900, rowFrames: rowFrames, pageCount: 2), 2)
    }

    func testAPageDraggedWithinTheListEndsUpWhereTheLineShowed() {
        XCTAssertEqual(PDFPageListInsertion.moveDestination(ofPage: 0, insertedAt: 3), 2, "the first page after the last of three")
        XCTAssertEqual(PDFPageListInsertion.moveDestination(ofPage: 2, insertedAt: 0), 0, "the last page before the first")
        XCTAssertEqual(PDFPageListInsertion.moveDestination(ofPage: 1, insertedAt: 1), 1, "let go just above itself: stays")
        XCTAssertEqual(PDFPageListInsertion.moveDestination(ofPage: 1, insertedAt: 2), 1, "let go just below itself: stays")
    }

    func testTheLineIsHalfwayBetweenTwoRowsOrJustOutsideTheEndOne() throws {
        XCTAssertEqual(try XCTUnwrap(PDFPageListInsertion.lineY(forInsertionIndex: 0, rowFrames: rowFrames)), 4)
        XCTAssertEqual(try XCTUnwrap(PDFPageListInsertion.lineY(forInsertionIndex: 1, rowFrames: rowFrames)), 231)
        XCTAssertEqual(try XCTUnwrap(PDFPageListInsertion.lineY(forInsertionIndex: 2, rowFrames: rowFrames)), 461)
        XCTAssertEqual(try XCTUnwrap(PDFPageListInsertion.lineY(forInsertionIndex: 3, rowFrames: rowFrames)), 688)
        XCTAssertNil(PDFPageListInsertion.lineY(forInsertionIndex: 7, rowFrames: rowFrames))
    }

    // MARK: What the drag carries

    private func vaultItem(named name: String?, transfer: VaultItemTransfer) throws -> NSItemProvider {
        let provider = NSItemProvider()
        let encoded = try JSONEncoder().encode(transfer)
        provider.registerDataRepresentation(forTypeIdentifier: UTType.graphiteVaultItem.identifier, visibility: .all) { completion in
            completion(encoded, nil)
            return nil
        }
        provider.suggestedName = name
        return provider
    }

    /// An item offered as `type`, as Files offers a file it drags.
    private static func provider(of itemData: Data, as type: UTType) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: type, visibility: .all) { completion in
            completion(itemData, nil)
            return nil
        }
        return provider
    }

    private func pdfItem(_ pdfData: Data) -> NSItemProvider {
        Self.provider(of: pdfData, as: .pdf)
    }

    func testOnlyAnItemThatMayBeAPDFIsTaken() throws {
        let transfer = VaultItemTransfer(path: "Handout.pdf")
        func mayBePDF(_ provider: NSItemProvider) -> Bool { PDFPageListDropReader.mayBePDF(provider) }
        XCTAssertTrue(mayBePDF(try vaultItem(named: "Handout.pdf", transfer: transfer)), "a PDF of the vault, by its name")
        XCTAssertFalse(mayBePDF(try vaultItem(named: "Diagram.png", transfer: transfer)), "a picture of the vault")
        XCTAssertTrue(mayBePDF(try vaultItem(named: nil, transfer: transfer)), "a vault item naming no file is read first")
        XCTAssertTrue(mayBePDF(pdfItem(try Self.pdfData(pageWidths: [300]))), "a PDF from Files")
        XCTAssertFalse(mayBePDF(NSItemProvider(object: "Some text" as NSString)))
        XCTAssertFalse(PDFPageListDropReader.mayCarryPDF([]))
    }

    func testAPageOfTheListIsReadBack() async throws {
        let page = PDFPageDragItem(sessionIdentifier: UUID(), pageIndex: 4)
        let provider = Self.provider(of: try JSONEncoder().encode(page), as: .graphitePDFPage)
        XCTAssertTrue(PDFPageListDropReader.carriesPage([provider]))
        XCTAssertFalse(PDFPageListDropReader.carriesPage([pdfItem(try Self.pdfData(pageWidths: [300]))]))
        let draggedPage = await PDFPageListDropReader.draggedPage([provider])
        let readBack = try XCTUnwrap(draggedPage)
        XCTAssertEqual(readBack.sessionIdentifier, page.sessionIdentifier)
        XCTAssertEqual(readBack.pageIndex, 4)
    }

    #if os(macOS)
    /// Whether the Mac's list takes a drag of `objects`, by its pasteboard.
    private func isTaken(_ objects: [any NSPasteboardWriting]) -> Bool {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.writeObjects(objects))
        return PDFPageListDropReader.mayCarryPageOrPDF(pasteboard)
    }

    private func pasteboardItem(_ data: Data, as type: UTType) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
        return item
    }

    func testAFinderFileIsTakenOnlyWhenTheDragsAddressesNameAPDF() {
        let picture = URL(fileURLWithPath: "/Users/someone/Diagram.png") as NSURL
        let handout = URL(fileURLWithPath: "/Users/someone/Handout.pdf") as NSURL
        XCTAssertFalse(isTaken([picture]), "the Finder drags a picture")
        XCTAssertTrue(isTaken([picture, handout]), "a picture and a PDF")
    }

    func testTheMacsListTakesAPageAPDFAndAVaultsPDFByTheDragsPasteboard() throws {
        let page = PDFPageDragItem(sessionIdentifier: UUID(), pageIndex: 4)
        XCTAssertTrue(isTaken([pasteboardItem(try JSONEncoder().encode(page), as: .graphitePDFPage)]))
        XCTAssertTrue(isTaken([pasteboardItem(try Self.pdfData(pageWidths: [300]), as: .pdf)]))
        XCTAssertTrue(isTaken([pasteboardItem(try JSONEncoder().encode(VaultItemTransfer(path: "Week 1/Handout.pdf")), as: .graphiteVaultItem)]))
        XCTAssertFalse(isTaken([pasteboardItem(try JSONEncoder().encode(VaultItemTransfer(path: "Diagram.png")), as: .graphiteVaultItem)]))
        XCTAssertTrue(isTaken([NSFilePromiseProvider(fileType: UTType.pdf.identifier, delegate: promises)]), "a PDF Mail promises")
        XCTAssertFalse(isTaken([NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: promises)]), "a picture Mail promises")
        XCTAssertFalse(isTaken(["Some text" as NSString]))
    }

    private let promises = FilePromises()

    private final class FilePromises: NSObject, NSFilePromiseProviderDelegate {
        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "Attachment" }
        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo location: URL) async throws {}
    }
    #endif

    func testItemsAreReadInTheDropsOrder() async throws {
        let vault = try TemporaryVault.make(prefix: "PDFPageListDropRead", for: self).root
        let vaultPDF = try Self.pdfData(pageWidths: [310, 320])
        try vaultPDF.write(to: vault.appendingPathComponent("Handout.pdf"))
        try Data([0x89, 0x50]).write(to: vault.appendingPathComponent("Diagram.png"))
        let filesPDF = try Self.pdfData(pageWidths: [330])
        let items = await PDFPageListDropReader.read([
            pdfItem(filesPDF),
            try vaultItem(named: "Handout.pdf", transfer: VaultItemTransfer(path: "Handout.pdf", vaultRoot: vault)),
            try vaultItem(named: "Diagram.png", transfer: VaultItemTransfer(path: "Diagram.png", vaultRoot: vault)),
            try vaultItem(named: "Gone.pdf", transfer: VaultItemTransfer(path: "Gone.pdf", vaultRoot: vault)),
        ])
        XCTAssertEqual(items, [.pdf(filesPDF), .pdf(vaultPDF), .notPDF, .unreadable])
    }

    // MARK: Inserting the pages

    /// A PDF whose pages are as wide as `pageWidths`, so a test tells them apart by their width.
    static func pdfData(pageWidths: [CGFloat], auxiliaryInfo: CFDictionary? = nil) throws -> Data {
        let pdfData = NSMutableData()
        let consumer = try XCTUnwrap(CGDataConsumer(data: pdfData as CFMutableData))
        var mediaBox = CGRect(x: 0, y: 0, width: 300, height: 400)
        let context = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &mediaBox, auxiliaryInfo))
        for width in pageWidths {
            let pageBox = CGRect(x: 0, y: 0, width: width, height: 400)
            let pageInfo = [kCGPDFContextMediaBox: NSData(bytes: [pageBox], length: MemoryLayout<CGRect>.size)] as CFDictionary
            context.beginPDFPage(pageInfo)
            context.endPDFPage()
        }
        context.closePDF()
        return pdfData as Data
    }

    private func openSession(pageWidths: [CGFloat], auxiliaryInfo: CFDictionary? = nil) async throws -> PDFSession {
        let location = try TemporaryVault.make(prefix: "PDFPageListDropSession", for: self).root.appendingPathComponent("Annotated handout.pdf")
        try Self.pdfData(pageWidths: pageWidths, auxiliaryInfo: auxiliaryInfo).write(to: location)
        return try await PDFSession.open(location)
    }

    private func pageWidths(of session: PDFSession) -> [CGFloat] {
        (0..<session.document.pageCount).compactMap { pageIndex in session.document.page(at: pageIndex)?.bounds(for: .mediaBox).width }
    }

    /// PDFKit leaves out the keys it does not know of annotations it read when it puts pages of several PDFs together.
    func testSeveralDroppedPDFsKeepWhatGraphiteNeedsToEditTheirPagesAgain() throws {
        let droppedPDFs = try ["first", "second"].map { boxName in
            let document = try XCTUnwrap(PDFDocument(data: try Self.pdfData(pageWidths: [300])))
            let box = PDFTextBox(name: boxName, runs: [PDFTextRun(text: "/typed in " + boxName, attributes: .plain)], origin: CGPoint(x: 20, y: 300),
                                 width: 200, height: 40, rotationRadians: 0,
                                 style: PDFTextBoxStyle(alignment: .left, borderColor: .black, borderWidth: 1, padding: 4))
            try PDFPageManager.apply(.addTextBox(page: 0, textBox: box), to: document, drawsInkOutlines: true)
            return try XCTUnwrap(PDFPageManager.writtenData(of: document))
        }
        let combined = try XCTUnwrap(PDFDocument(data: try PDFPageListDropReader.combined(droppedPDFs)))
        XCTAssertEqual(combined.pageCount, 2)
        let boxes = (0..<combined.pageCount).flatMap { pageIndex in combined.page(at: pageIndex)?.annotations ?? [] }
        XCTAssertEqual(boxes.filter(PDFTextBox.hasRecord).count, 2)
        XCTAssertEqual(boxes.compactMap(PDFTextBox.init(annotation:)).map(\.plainText), ["/typed in first", "/typed in second"])
    }

    func testTheLinksOfSeveralDroppedPDFsLeadToTheirOwnPages() throws {
        /// A PDF of two pages, the first with a link to the second. PDFKit writes a new link right only when it writes the
        /// list of pages anew, as after a page was put in.
        func linkedPDF(pageWidths: [CGFloat]) throws -> Data {
            let document = try XCTUnwrap(PDFDocument(data: try Self.pdfData(pageWidths: [pageWidths[0]])))
            let secondPage = try XCTUnwrap(PDFDocument(data: try Self.pdfData(pageWidths: [pageWidths[1]]))?.page(at: 0)?.copy() as? PDFPage)
            document.insert(secondPage, at: 1)
            let link = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 20), forType: .link, withProperties: nil)
            link.destination = PDFDestination(page: secondPage, at: CGPoint(x: 0, y: 100))
            document.page(at: 0)?.addAnnotation(link)
            return try XCTUnwrap(document.dataRepresentation())
        }
        let droppedPDFs = [try linkedPDF(pageWidths: [301, 302]), try linkedPDF(pageWidths: [303, 304])]
        let combined = try XCTUnwrap(PDFDocument(data: try PDFPageListDropReader.combined(droppedPDFs)))
        let widthsOfPagesLedTo = (0..<combined.pageCount).flatMap { pageIndex in combined.page(at: pageIndex)?.annotations ?? [] }.map { link in
            (link.destination ?? (link.action as? PDFActionGoTo)?.destination)?.page?.bounds(for: .mediaBox).width
        }
        XCTAssertEqual(widthsOfPagesLedTo, [302, 304])
    }

    func testADroppedPDFsPagesGoWhereItWasLetGoAsOneUndoStep() async throws {
        let session = try await openSession(pageWidths: [100, 101, 102])
        try await session.insertDroppedPDFs([try Self.pdfData(pageWidths: [200, 201])], at: 1)
        XCTAssertEqual(pageWidths(of: session), [100, 200, 201, 101, 102])
        XCTAssertEqual(session.pageCount, 5)
        XCTAssertEqual(session.currentPageIndex, 1, "the first inserted page is shown")
        XCTAssertEqual(session.undoManager.undoActionName, "Insert PDF")
        session.undoManager.undo()
        XCTAssertEqual(pageWidths(of: session), [100, 101, 102], "one Undo takes every inserted page out")
        XCTAssertFalse(session.undoManager.canUndo)
        session.undoManager.redo()
        XCTAssertEqual(pageWidths(of: session), [100, 200, 201, 101, 102])
    }

    /// The links are taken out of the bytes when many pages hold some, and Undo and Redo keep the pages without them.
    func testTheLinksOfManyInsertedPagesLeadToThemAfterUndoRedoAndAnUndoneDeletion() async throws {
        let pageCount = 24, widths = (0..<pageCount).map { pageIndex in CGFloat(300 + pageIndex) }
        let book = try XCTUnwrap(PDFDocument(data: try Self.pdfData(pageWidths: Array(widths.dropLast()))))
        // PDFKit writes new links right only when it writes the list of pages anew, as after a page was put in.
        book.insert(try XCTUnwrap(PDFDocument(data: try Self.pdfData(pageWidths: [widths[pageCount - 1]]))?.page(at: 0)?.copy() as? PDFPage), at: pageCount - 1)
        for pageIndex in 0..<pageCount {
            let link = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 50, height: 20), forType: .link, withProperties: nil)
            link.destination = PDFDestination(page: try XCTUnwrap(book.page(at: (pageIndex + 5) % pageCount)), at: CGPoint(x: 0, y: 100))
            book.page(at: pageIndex)?.addAnnotation(link)
        }
        let session = try await openSession(pageWidths: [100, 101])
        func widthsOfPagesLedTo() -> [CGFloat?] {
            (1...pageCount).map { pageIndex in
                session.document.page(at: pageIndex)?.annotations.first.flatMap { link in link.destination ?? (link.action as? PDFActionGoTo)?.destination }?
                    .page?.bounds(for: .mediaBox).width
            }
        }
        let expectedWidths = (0..<pageCount).map { pageIndex in Optional(widths[(pageIndex + 5) % pageCount]) }

        try await session.insertDroppedPDFs([try XCTUnwrap(book.dataRepresentation())], at: 1)
        XCTAssertEqual(pageWidths(of: session), [100] + widths + [101])
        XCTAssertEqual(widthsOfPagesLedTo(), expectedWidths, "inserted")
        session.undoManager.undo()
        XCTAssertEqual(pageWidths(of: session), [100, 101])
        session.undoManager.redo()
        XCTAssertEqual(pageWidths(of: session), [100] + widths + [101])
        XCTAssertEqual(widthsOfPagesLedTo(), expectedWidths, "inserted again")
        try await session.deletePages(at: Array(1...pageCount))
        XCTAssertEqual(pageWidths(of: session), [100, 101])
        session.undoManager.undo()
        XCTAssertEqual(pageWidths(of: session), [100] + widths + [101])
        XCTAssertEqual(widthsOfPagesLedTo(), expectedWidths, "deleted and put back")
        XCTAssertNil(session.errorMessage)
    }

    func testPDFsGoBeforeTheFirstPageAndAfterTheLast() async throws {
        let session = try await openSession(pageWidths: [100, 101])
        try await session.insertDroppedPDFs([try Self.pdfData(pageWidths: [200])], at: 0)
        XCTAssertEqual(pageWidths(of: session), [200, 100, 101])
        try await session.insertDroppedPDFs([try Self.pdfData(pageWidths: [300])], at: session.pageCount)
        XCTAssertEqual(pageWidths(of: session), [200, 100, 101, 300])
    }

    func testSeveralDroppedPDFsAreOneStepInTheDropsOrder() async throws {
        let session = try await openSession(pageWidths: [100, 101])
        try await session.insertDroppedPDFs([try Self.pdfData(pageWidths: [200, 201]), try Self.pdfData(pageWidths: [300])], at: 1)
        XCTAssertEqual(pageWidths(of: session), [100, 200, 201, 300, 101])
        XCTAssertEqual(session.undoManager.undoActionName, "Insert PDFs")
        session.undoManager.undo()
        XCTAssertEqual(pageWidths(of: session), [100, 101])
        XCTAssertFalse(session.undoManager.canUndo)
    }

    func testAPasswordProtectedOrUnreadableDroppedPDFInsertsNothing() async throws {
        let session = try await openSession(pageWidths: [100, 101])
        let lockedInfo = [kCGPDFContextOwnerPassword: "owner", kCGPDFContextUserPassword: "user"] as CFDictionary
        await assertInsertsNothing([try Self.pdfData(pageWidths: [200], auxiliaryInfo: lockedInfo)], at: 1, in: session)
        await assertInsertsNothing([Data("not a PDF".utf8)], at: 1, in: session)
        XCTAssertEqual(pageWidths(of: session), [100, 101])
        XCTAssertFalse(session.undoManager.canUndo)
    }

    func testAProtectedPDFTakesNoPages() async throws {
        let session = try await openSession(pageWidths: [100, 101], auxiliaryInfo: [kCGPDFContextOwnerPassword: "owner", kCGPDFContextUserPassword: ""] as CFDictionary)
        XCTAssertTrue(session.isProtected)
        await assertInsertsNothing([try Self.pdfData(pageWidths: [200])], at: 1, in: session)
        XCTAssertEqual(session.document.pageCount, 2)
    }

    private func assertInsertsNothing(_ droppedPDFs: [Data], at insertionIndex: Int, in session: PDFSession, line: UInt = #line) async {
        do {
            try await session.insertDroppedPDFs(droppedPDFs, at: insertionIndex)
            XCTFail("The pages were inserted.", line: line)
        } catch {} // Refused, as it should be.
    }
}
