/**
 * File: NotebookCoverPageTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: The notebook's cover page: its size, its title as text, its colour, a colour picked included.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import XCTest
import CoreGraphics
import PDFKit
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteApple

final class NotebookCoverPageTests: XCTestCase {
    func testTheCoverIsAPageOfTheGivenSizeWithTheTitleAsText() throws {
        let data = try NotebookCoverPage.pageData(title: "Signals and Systems", color: .blue, pageSize: CGSize(width: 595, height: 842))
        let page = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0))
        XCTAssertEqual(page.bounds(for: .mediaBox).size, CGSize(width: 595, height: 842))
        let text = try XCTUnwrap(page.string).replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        XCTAssertTrue(text.contains("Signals and Systems"), "The title is text, so Preview and search read it.")
    }

    func testALongTitleIsWrappedAndWhole() throws {
        let title = "Introduction to the Theory of Computation and Complexity, Lecture Notes of the Autumn Semester"
        let data = try NotebookCoverPage.pageData(title: title, color: .graphite, pageSize: CGSize(width: 420, height: 595))
        let text = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0)?.string).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        XCTAssertTrue(text.contains("Introduction"))
        XCTAssertTrue(text.contains("Semester"))
    }

    func testALongWordIsMadeSmallerNotBrokenAcrossLines() throws {
        let data = try NotebookCoverPage.pageData(title: "Thermodynamics", color: .red, pageSize: CGSize(width: 420, height: 595))
        let text = try XCTUnwrap(PDFDocument(data: data)?.page(at: 0)?.string)
        XCTAssertTrue(text.contains("Thermodynamics"), "A word is never broken across two lines: \(text).")
    }

    func testAPageWithNoSizeIsRefused() {
        XCTAssertThrowsError(try NotebookCoverPage.pageData(title: "A", color: .red, pageSize: .zero))
    }

    func testTheCoverGoesFirstAtTheSizeOfThePagesAfterIt() throws {
        let paper = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .ruled, width: 420, height: 595), pageCount: 3)
        let covered = try NotebookCoverPage.prepending(coverTitled: "Lab", color: .green, to: paper)
        let document = try XCTUnwrap(PDFDocument(data: covered))
        XCTAssertEqual(document.pageCount, 4)
        XCTAssertTrue(try XCTUnwrap(document.page(at: 0)?.string).contains("Lab"))
        XCTAssertEqual(document.page(at: 0)?.bounds(for: .mediaBox).size, CGSize(width: 420, height: 595))
        XCTAssertEqual(document.page(at: 1)?.bounds(for: .mediaBox).size, CGSize(width: 420, height: 595))
    }

    /// A paper template can be a page turned a quarter, as scanners and slide programs write them: it is shown lying on its side.
    func testTheCoverOfTurnedPagesLiesOnItsSideAsTheyDo() throws {
        let turned = try XCTUnwrap(PDFDocument(data: try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .ruled, width: 420, height: 595))))
        try XCTUnwrap(turned.page(at: 0)).rotation = 90
        let paper = try XCTUnwrap(turned.dataRepresentation())
        let coverPage = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank, width: 300, height: 300))
        for covered in [try NotebookCoverPage.prepending(coverTitled: "Lab", color: .green, to: paper),
                        try NotebookCoverPage.prepending(coverPageData: coverPage, to: paper)] {
            let cover = try XCTUnwrap(PDFDocument(data: covered)?.page(at: 0))
            XCTAssertEqual(LibraryPreviewLoader.displayedSize(of: cover), CGSize(width: 595, height: 420))
        }
    }

    func testTheCoverIsOfItsColorAndNotOnlyWhite() throws {
        let image = try XCTUnwrap(NotebookCoverPage.previewImage(title: "", color: .red, pageSize: CGSize(width: 100, height: 100), longerSidePixels: 50))
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertGreaterThan(Int(pixels[0]), 150, "Red at a corner.")
        XCTAssertLessThan(Int(pixels[2]), 100)
    }

    func testTheTitleIsDarkOnLightColorsAndLightOnDarkOnes() {
        XCTAssertTrue(NotebookCoverColor.yellow.usesDarkTitle)
        XCTAssertFalse(NotebookCoverColor.blue.usesDarkTitle)
        XCTAssertFalse(NotebookCoverColor.graphite.usesDarkTitle)
    }

    func testEveryColorHasItsOwnHexAndName() {
        XCTAssertEqual(Set(NotebookCoverColor.presets.map(\.colorHex)).count, NotebookCoverColor.presets.count)
        XCTAssertTrue(NotebookCoverColor.presets.allSatisfy { color in color.colorHex.hasPrefix("#") && color.colorHex.count == 7 })
        XCTAssertEqual(NotebookCoverColor.orange.title, "Orange")
    }

    /// Any color picked with the system's color picker fills the cover (asked 2026-12-11), its title in ink that reads on it.
    func testAPickedColorFillsTheCoverAndKeepsItsHex() throws {
        let picked = try XCTUnwrap(NotebookCoverColor(hex: "#1A7F6B"))
        XCTAssertEqual(picked.colorHex, "#1a7f6b")
        XCTAssertFalse(NotebookCoverColor.presets.contains(picked))
        XCTAssertFalse(picked.usesDarkTitle, "A dark teal takes a light title.")
        XCTAssertTrue(try XCTUnwrap(NotebookCoverColor(hex: "#f4e9b0")).usesDarkTitle, "A pale yellow takes a dark title.")
        XCTAssertNil(NotebookCoverColor(hex: "teal"))
        let image = try XCTUnwrap(NotebookCoverPage.previewImage(title: "Teal", color: picked, pageSize: CGSize(width: 100, height: 140), longerSidePixels: 140))
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(Int(pixels[0]), 0x1A, accuracy: 2, "Red at a corner.")
        XCTAssertEqual(Int(pixels[1]), 0x7F, accuracy: 2, "Green at a corner.")
        XCTAssertEqual(Int(pixels[2]), 0x6B, accuracy: 2, "Blue at a corner.")
    }
}
