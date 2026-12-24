/**
 * File: PDFOtherAppsInkCombiningTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: A long run of strokes another app wrote, without Graphite's group, is shown as one annotation that draws
 *              them all as PDFKit draws them, only where nothing PDFKit draws comes after it on the page; saving keeps
 *              every stroke in the file.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
import XCTest
import PDFKit
import GraphiteCore
import GraphiteApple
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class PDFOtherAppsInkCombiningTests: XCTestCase {
    /// 900 pixels wide is 675 high, so a run's picture is drawn pixel for pixel; a page whose height at that width is not a
    /// whole number of pixels stretches the picture by a fraction of a pixel, which blurs about 2 % of dense ink's edges.
    private static let pageSize = CGSize(width: 800, height: 600)
    private var vault: TemporaryVault!

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "PDFOtherAppsInkCombining", for: self)
    }

    func testARunOfOtherAppsStrokesIsShownAsOneAnnotationThatDrawsThemAsPDFKitDoes() async throws {
        let location = try writeNotebook(named: "Run", otherAppsStrokes: 200)
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let ink = Self.inkAnnotations(on: page)
        XCTAssertEqual(ink.count, 1, "The shown page holds the run as its first stroke.")
        let combinedGroup = try XCTUnwrap(ink.first?.combinedInkGroup)
        XCTAssertEqual(combinedGroup.otherAppsInk, PDFShownInkCombining.OtherAppsInkRun(placesInFile: 0..<200, placeOnShownPage: 0))
        XCTAssertEqual(combinedGroup.strokes.count, 200)
        try await checkThePageDrawsAsPDFKitDraws(page, of: location)
    }

    func testTwoRunsBetweenLinksAreEachShownByTheirFirstStroke() async throws {
        let location = try writeNotebook(named: "TwoRuns", otherAppsStrokes: 180)
        try rewrite(location) { page in
            let annotations = page.annotations
            for annotation in annotations.suffix(80) { page.removeAnnotation(annotation) }
            page.addAnnotation(Self.link())
            for annotation in annotations.suffix(80) { page.addAnnotation(annotation) }
            page.addAnnotation(Self.link())
        }
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let runs = Self.inkAnnotations(on: page).compactMap(\.combinedInkGroup?.otherAppsInk)
        XCTAssertEqual(runs, [PDFShownInkCombining.OtherAppsInkRun(placesInFile: 0..<100, placeOnShownPage: 0),
                              PDFShownInkCombining.OtherAppsInkRun(placesInFile: 100..<180, placeOnShownPage: 1)])
        XCTAssertEqual(Self.inkAnnotations(on: page).count, 2)
        try await checkThePageDrawsAsPDFKitDraws(page, of: location)
    }

    /// A run is shown by its first stroke: a stroke the file hides draws nothing and begins no run, as the run's picture
    /// would be hidden with it.
    func testAHiddenStrokeBeginsNoRun() async throws {
        let location = try writeNotebook(named: "HiddenFirst", otherAppsStrokes: 100)
        try rewrite(location) { page in page.annotations.first?.shouldDisplay = false }
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        let page = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertEqual(Self.inkAnnotations(on: page).count, 2)
        XCTAssertEqual(Self.inkAnnotations(on: page).compactMap(\.combinedInkGroup?.otherAppsInk),
                       [PDFShownInkCombining.OtherAppsInkRun(placesInFile: 1..<100, placeOnShownPage: 1)])
        try await checkThePageDrawsAsPDFKitDraws(page, of: location)
    }

    /// The run's picture is shown over everything PDFKit draws on the page: a mark after it, which PDFKit draws over it,
    /// keeps the run stroke by stroke.
    func testAMarkAfterARunKeepsItStrokeByStroke() async throws {
        let location = try writeNotebook(named: "MarkAfter", otherAppsStrokes: 100)
        try rewrite(location) { page in
            let square = PDFAnnotation(bounds: CGRect(x: 100, y: 100, width: 200, height: 100), forType: .square, withProperties: nil)
            square.color = .red
            page.addAnnotation(square)
        }
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        let page = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertEqual(Self.inkAnnotations(on: page).count, 100)
        XCTAssertNil(Self.inkAnnotations(on: page).first?.combinedInkGroup)
    }

    /// A short run after a long one is drawn by PDFKit, over the long one's picture if it were combined.
    func testAShortRunAfterALongRunKeepsBothStrokeByStroke() async throws {
        let location = try writeNotebook(named: "ShortAfter", otherAppsStrokes: 110)
        try rewrite(location) { page in
            let annotations = page.annotations
            for annotation in annotations.suffix(10) { page.removeAnnotation(annotation) }
            page.addAnnotation(Self.link())
            for annotation in annotations.suffix(10) { page.addAnnotation(annotation) }
        }
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        XCTAssertEqual(Self.inkAnnotations(on: try XCTUnwrap(session.document.page(at: 0))).count, 110)
    }

    /// Graphite's own group, written before another app's strokes, and the run after it are both combined, drawn in the
    /// page's order.
    func testAGraphiteGroupAndARunAfterItAreBothCombined() async throws {
        let location = vault.location(of: "Both.pdf")
        try DenseHandwritingNotebook.write(pageCount: 1, strokesPerPage: 100, otherAppsStrokesPerPage: 100, to: location, pageSize: Self.pageSize)
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let holders = page.annotations.filter { annotation in annotation.type == "Ink" }
        XCTAssertEqual(holders.count, 2)
        XCTAssertNil(holders.first?.combinedInkGroup?.otherAppsInk, "Graphite's group first.")
        XCTAssertEqual(holders.last?.combinedInkGroup?.otherAppsInk?.placesInFile, 0..<100)
        XCTAssertNotNil(PDFInkGroups.editableGroup(on: page), "Graphite's group stays editable.")
        try await checkThePageDrawsAsPDFKitDraws(page, of: location)
    }

    /// Some programs write a link in the page's list of annotations itself, and PDFKit leaves it there: the shown page lost
    /// it once the page's ink was combined (HUNT-646).
    func testALinkWrittenInThePagesListOfAnnotationsStaysOnTheShownPage() async throws {
        let location = vault.location(of: "LinkInList.pdf")
        try Self.pageWithALinkInItsAnnotationList().write(to: location)
        let strokePath = CGMutablePath()
        strokePath.move(to: CGPoint(x: 1, y: 1))
        strokePath.addLine(to: CGPoint(x: 11, y: 11))
        #if canImport(UIKit)
        let inkPath = UIBezierPath(cgPath: strokePath)
        #else
        let inkPath = NSBezierPath(cgPath: strokePath)
        #endif
        try rewrite(location) { page in
            for strokeIndex in 0..<100 {
                let stroke = PDFAnnotation(bounds: CGRect(x: 100 + strokeIndex * 4, y: 200, width: 12, height: 12), forType: .ink, withProperties: nil)
                stroke.add(inkPath)
                page.addAnnotation(stroke)
            }
        }
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        let page = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertEqual(Self.inkAnnotations(on: page).count, 1, "The strokes are combined.")
        let link = try XCTUnwrap(page.annotations.first { annotation in annotation.type == "Link" })
        XCTAssertEqual(link.url?.absoluteString, "https://example.com/(slides)")
        XCTAssertEqual(link.bounds, CGRect(x: 10, y: 10, width: 90, height: 20))
    }

    func testSavingKeepsEveryOtherAppsStrokeInTheFile() async throws {
        let location = try writeNotebook(named: "Saved", otherAppsStrokes: 150)
        let session = try await PDFSession.open(location, combinesDenseInk: true)
        XCTAssertEqual(Self.inkAnnotations(on: try XCTUnwrap(session.document.page(at: 0))).count, 1)
        try session.apply(.rotate(page: 0, clockwise: true))
        try await session.save()
        let saved = try XCTUnwrap(PDFDocument(url: location)?.page(at: 0))
        XCTAssertEqual(PDFShownInkCombining.otherAppsInk(of: saved.annotations).count, 150)
        XCTAssertEqual(saved.rotation, 90)
    }

    // MARK: Making the PDF

    private func writeNotebook(named name: String, otherAppsStrokes: Int) throws -> URL {
        let location = vault.location(of: "\(name).pdf")
        try DenseHandwritingNotebook.write(pageCount: 1, strokesPerPage: 0, otherAppsStrokesPerPage: otherAppsStrokes, to: location, pageSize: Self.pageSize)
        return location
    }

    /// A PDF of one empty page whose `/Annots` array holds a link's dictionary, not a reference to it.
    private static func pageWithALinkInItsAnnotationList() -> Data {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 800 600] /Annots [<< /Type /Annot /Subtype /Link /Rect [10 10 100 30] /Border [0 0 0] "
                + "/A << /S /URI /URI (https://example.com/\\(slides\\)) >> >>] >>",
        ]
        var text = "%PDF-1.4\n"
        var crossReferences = "0000000000 65535 f \n"
        for (objectIndex, object) in objects.enumerated() {
            crossReferences += String(format: "%010d 00000 n \n", text.utf8.count)
            text += "\(objectIndex + 1) 0 obj\n\(object)\nendobj\n"
        }
        let crossReferenceOffset = text.utf8.count
        text += "xref\n0 \(objects.count + 1)\n\(crossReferences)trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(crossReferenceOffset)\n%%EOF\n"
        return Data(text.utf8)
    }

    /// Changes the file's first page as another app would, and writes it again.
    private func rewrite(_ location: URL, change: (PDFPage) -> Void) throws {
        let document = try XCTUnwrap(PDFDocument(url: location))
        change(try XCTUnwrap(document.page(at: 0)))
        try XCTUnwrap(document.dataRepresentation()).write(to: location, options: .atomic)
    }

    private static func link() -> PDFAnnotation {
        let link = PDFAnnotation(bounds: CGRect(x: 10, y: 10, width: 40, height: 20), forType: .link, withProperties: nil)
        link.url = URL(string: "https://example.com")
        return link
    }

    private static func inkAnnotations(on page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter { annotation in annotation.type == "Ink" }
    }

    // MARK: Looking at the result

    /// The shown page, each run's picture drawn, against PDFKit's drawing of the page read from the file.
    private func checkThePageDrawsAsPDFKitDraws(_ page: PDFPage, of location: URL) async throws {
        let cropBox = page.bounds(for: .cropBox)
        let width = 900, height = Int((900 * cropBox.height / cropBox.width).rounded())
        let renderer = PDFPageInkRenderer(clock: LiveApplicationClock(), turns: nil)
        for combinedGroup in page.annotations.compactMap(\.combinedInkGroup) {
            let picture = await PDFPageInkRenderer.picture(of: combinedGroup, on: page, pixelSize: CGSize(width: width, height: height), with: renderer)
            combinedGroup.show(try XCTUnwrap(picture))
        }
        let shown = try Self.drawing(of: page, width: width, height: height)
        let reference = try Self.drawing(of: try XCTUnwrap(PDFDocument(url: location)?.page(at: 0)), width: width, height: height)
        var inkPixels = 0, differingPixels = 0
        for offset in stride(from: 0, to: reference.count, by: 4) {
            if reference[offset] < 200 || reference[offset + 1] < 200 || reference[offset + 2] < 200 { inkPixels += 1 }
            if (0..<3).contains(where: { channel in abs(Int(shown[offset + channel]) - Int(reference[offset + channel])) > 42 }) { differingPixels += 1 }
        }
        XCTAssertGreaterThan(inkPixels, 1_000)
        XCTAssertLessThan(Double(differingPixels), Double(inkPixels) * 0.001, "The runs draw their strokes as PDFKit draws them.")
    }

    /// The page drawn over white as PDFKit draws it, with its annotations: on the Mac a combined run's one stroke draws its
    /// picture.
    private static func drawing(of page: PDFPage, width: Int, height: Int) throws -> [UInt8] {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cropBox = page.bounds(for: .cropBox)
        context.scaleBy(x: CGFloat(width) / cropBox.width, y: CGFloat(width) / cropBox.width)
        page.draw(with: .cropBox, to: context)
        let data = try XCTUnwrap(context.data)
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: context.bytesPerRow * height))
    }
}
