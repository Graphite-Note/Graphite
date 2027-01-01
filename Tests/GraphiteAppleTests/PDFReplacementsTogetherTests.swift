/**
 * File: PDFReplacementsTogetherTests.swift
 * ----------------------------------------
 * Layer: Tests
 * Description: Objects of a PDF page replaced together: the page ends in the order that replacing them one by one gives, and
 *              what lies over them is taken off the page and put back once, not once for each.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 01/01/2027
 */
import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteApple

final class PDFReplacementsTogetherTests: XCTestCase {
    /// Counts what is added to it.
    private final class CountingPage: PDFPage {
        private(set) var addedCount = 0

        override func addAnnotation(_ annotation: PDFAnnotation) {
            addedCount += 1
            super.addAnnotation(annotation)
        }
    }

    private final class CountingPagesDelegate: NSObject, PDFDocumentDelegate {
        func classForPage() -> AnyClass { CountingPage.self }
    }

    private let countingPages = CountingPagesDelegate()
    private let blue = PDFTextColor(red: 0, green: 0, blue: 1)

    private func imageData() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 0.5, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return try ImageEncoding.pngData(from: XCTUnwrap(context.makeImage()))
    }

    private func shape(_ name: String, at x: Double) -> PDFShape {
        PDFShape(name: name, kind: .oval, start: CGPoint(x: x, y: 280), end: CGPoint(x: x + 40, y: 340), borderColor: blue, lineWidth: 2)
    }

    private func box(_ name: String, at x: Double) -> PDFTextBox {
        PDFTextBox(name: name, runs: [PDFTextRun(text: "https://example.com", attributes: .plain)], origin: CGPoint(x: x, y: 100), width: 120, height: 30,
                   rotationRadians: 0, style: .plain)
    }

    private func picture(_ name: String, at x: Double) throws -> PDFPicture {
        PDFPicture(name: name, imageData: try imageData(), bounds: CGRect(x: x, y: 400, width: 60, height: 60), quarterTurns: 0,
                   sectionLinkAddress: "obsidian://open?vault=Vault&file=Note%23Section", sectionTextDigest: "digest")
    }

    /// Objects of each kind under, among and over other applications' marks and, where asked for, strokes of ink.
    private func document(strokeCount: Int) throws -> (document: PDFDocument, page: CountingPage) {
        let pageData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 600)
        let context = try XCTUnwrap(CGContext(consumer: XCTUnwrap(CGDataConsumer(data: pageData)), mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        let document = try XCTUnwrap(PDFDocument(data: pageData as Data))
        document.delegate = countingPages
        let page = try XCTUnwrap(document.page(at: 0) as? CountingPage)
        func addMark(_ name: String, _ kind: PDFAnnotationSubtype) {
            let mark = PDFAnnotation(bounds: CGRect(x: 30, y: 290, width: 200, height: 20), forType: kind, withProperties: nil)
            mark.userName = name
            page.addAnnotation(mark)
        }
        addMark("under", .highlight)
        try PDFPageManager.apply(.addPicture(page: 0, picture: picture("picture 1", at: 20)), to: document)
        try PDFPageManager.apply(.addShape(page: 0, shape: shape("shape 1", at: 20)), to: document)
        addMark("link", .link)
        addMark("between", .highlight)
        try PDFPageManager.apply(.addShape(page: 0, shape: shape("shape 2", at: 60)), to: document)
        try PDFPageManager.apply(.addTextBox(page: 0, textBox: box("box 1", at: 20)), to: document)
        let strokes = (0..<strokeCount).map { number in
            PortableInkStroke(name: "stroke \(number)", segments: [[CGPoint(x: 30 + number % 300, y: 290), CGPoint(x: 40 + number % 300, y: 300)]],
                              width: 2, red: 0, green: 0, blue: 0, alpha: 1, outline: nil)
        }
        let ink = PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: strokes, editableRecord: nil)
        try PDFPageManager.apply(.updateInk(ink), to: document)
        try PDFPageManager.apply(.addTextBox(page: 0, textBox: box("box 2", at: 200)), to: document)
        addMark("over", .highlight)
        return (document, page)
    }

    private func order(_ page: PDFPage, leavingOutLinks: Bool = true) -> [String] {
        page.annotations.filter { annotation in annotation.type != "Popup" && !(leavingOutLinks && annotation.type == "Link") }
            .map { annotation in annotation.persistentName ?? annotation.userName ?? "unnamed" }
    }

    private func reference(_ name: String, _ type: String, _ bounds: CGRect) -> PDFAnnotationReference {
        PDFAnnotationReference(pageIndex: 0, name: name, annotationType: type, bounds: bounds)
    }

    private func replacementOfShape(_ name: String, from x: Double, to newX: Double) -> PDFEdit {
        let former = shape(name, at: x)
        return .replaceShape(reference(name, former.kind.annotationTypeName, former.bounds), with: shape(name, at: newX))
    }

    private func replacements() throws -> [PDFEdit] {
        [replacementOfShape("shape 1", from: 20, to: 25), replacementOfShape("shape 2", from: 60, to: 65),
         .replaceTextBox(box("box 1", at: 20).reference(onPageAt: 0), with: box("box 1", at: 30)),
         .replacePicture(try picture("picture 1", at: 20).reference(onPageAt: 0), with: try picture("picture 1", at: 30)),
         .replaceTextBox(box("box 2", at: 200).reference(onPageAt: 0), with: box("box 2", at: 210)),
         // One of them a second time.
         replacementOfShape("shape 1", from: 25, to: 35)]
    }

    func testReplacedTogetherThePageIsInTheOrderOfReplacingOneByOne() throws {
        let (oneByOne, pageOneByOne) = try document(strokeCount: 3), (together, pageTogether) = try document(strokeCount: 3)
        let formerOrder = order(pageOneByOne)
        XCTAssertEqual(order(pageTogether), formerOrder)
        XCTAssertEqual(formerOrder.filter { name in !name.hasPrefix("stroke") },
                       ["under", "picture 1", "shape 1", "between", "shape 2", "box 1", "box 2", "over"])
        for edit in try replacements() { try PDFPageManager.apply(edit, to: oneByOne) }
        try PDFPageManager.replacingObjectsTogether(in: together) {
            for edit in try replacements() { try PDFPageManager.apply(edit, to: together) }
        }
        XCTAssertEqual(order(pageOneByOne), formerOrder)
        XCTAssertEqual(order(pageTogether), formerOrder)
        XCTAssertEqual(PDFPageManager.textBoxes(on: pageTogether).map(\.origin.x), [30, 210])
        XCTAssertEqual(pageTogether.annotations.filter(PDFShape.isShape).map(\.bounds), pageOneByOne.annotations.filter(PDFShape.isShape).map(\.bounds))
        // Every link is there once, over its picture or text, and the other application's keeps its place.
        func links(_ page: PDFPage) -> Set<String> {
            Set(page.annotations.filter { annotation in annotation.type == "Link" }.map { link in "\(link.url?.absoluteString ?? "none") \(link.bounds)" })
        }
        XCTAssertEqual(links(pageTogether), links(pageOneByOne))
        XCTAssertEqual(pageTogether.annotations.count, pageOneByOne.annotations.count)
    }

    func testAnEditThatIsNoReplacementAndAPlaceReadFindThePageInOrder() throws {
        let (document, page) = try document(strokeCount: 2)
        let formerOrder = order(page)
        try PDFPageManager.replacingObjectsTogether(in: document) {
            try PDFPageManager.apply(replacementOfShape("shape 1", from: 20, to: 25), to: document)
            XCTAssertEqual(order(page).last, "shape 1", "Until then the replacement is at the end.")
            let moved = reference("shape 1", "Circle", shape("shape 1", at: 25).bounds)
            let place = try XCTUnwrap(PDFPageManager.place(of: moved, on: page))
            XCTAssertEqual(order(page), formerOrder)
            try PDFPageManager.apply(replacementOfShape("shape 2", from: 60, to: 65), to: document)
            try PDFPageManager.apply(.removeAnnotation(moved), to: document)
            XCTAssertEqual(order(page), formerOrder.filter { name in name != "shape 1" })
            try PDFPageManager.apply(.addShape(page: 0, shape: shape("shape 1", at: 25)), to: document)
            try PDFPageManager.apply(.putBack(moved, place), to: document)
        }
        XCTAssertEqual(order(page), formerOrder)
        XCTAssertNil(document.replacementsTogether)
    }

    func testWhatLiesOverTheObjectsIsPutBackOnce() throws {
        let strokeCount = 200
        let (document, page) = try document(strokeCount: strokeCount)
        let addedBefore = page.addedCount
        try PDFPageManager.replacingObjectsTogether(in: document) {
            for number in 0..<10 { try PDFPageManager.apply(replacementOfShape("shape 1", from: 20 + Double(number), to: 21 + Double(number)), to: document) }
            try PDFPageManager.apply(replacementOfShape("shape 2", from: 60, to: 65), to: document)
        }
        XCTAssertLessThan(page.addedCount - addedBefore, strokeCount + 30, "Not once for each of the 11 replacements.")
        XCTAssertGreaterThanOrEqual(page.addedCount - addedBefore, strokeCount)
    }

    func testTheWrittenDocumentHasTheSameOrder() throws {
        let (document, page) = try document(strokeCount: 3)
        let formerOrder = order(page)
        let addedBefore = page.addedCount
        try PDFPageManager.replay(try replacements(), on: document)
        XCTAssertEqual(order(page), formerOrder)
        XCTAssertLessThan(page.addedCount - addedBefore, 30)
        let saved = try XCTUnwrap(PDFDocument(data: XCTUnwrap(document.dataRepresentation()))?.page(at: 0))
        XCTAssertEqual(order(saved), formerOrder)
    }

    func testAFailedReplacementLeavesTheOthersInOrder() throws {
        let (document, page) = try document(strokeCount: 2)
        let formerOrder = order(page)
        XCTAssertThrowsError(try PDFPageManager.replacingObjectsTogether(in: document) {
            try PDFPageManager.apply(replacementOfShape("shape 1", from: 20, to: 25), to: document)
            try PDFPageManager.apply(replacementOfShape("gone", from: 300, to: 310), to: document)
        })
        XCTAssertEqual(order(page), formerOrder)
        XCTAssertNil(document.replacementsTogether)
    }
}
