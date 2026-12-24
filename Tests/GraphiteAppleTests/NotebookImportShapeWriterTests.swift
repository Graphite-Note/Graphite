/**
 * File: NotebookImportShapeWriterTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Imported shapes written as Graphite's editable shapes, and pictures, shapes and text boxes in their order
 *              and on their side of the ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import XCTest
import CoreGraphics
import PDFKit
import GraphiteCore
import NotebookImport
import GraphiteTestSupport
@testable import GraphiteApple

/// Imported shapes written with `NotebookImportWriter` and read back with PDFKit from the saved file: standard shape
/// annotations with their box, colours, opacity and dashes, drawn where the source draws them, and stacked with the ink.
final class NotebookImportShapeWriterTests: XCTestCase {
    private struct OnePicture: ImportSourceFiles {
        let imageData: Data
        func contents(of file: ImportedSourceFile) throws -> Data { imageData }
    }

    private static let pageSize = CGSize(width: 300, height: 400)
    private static let red = NotebookImportColor(red: 1, green: 0, blue: 0, alpha: 1)
    private static let green = NotebookImportColor(red: 0, green: 1, blue: 0, alpha: 1)
    private static let blue = NotebookImportColor(red: 0, green: 0, blue: 1, alpha: 1)

    // MARK: Round trip

    func testShapesComeBackFromTheSavedFileAsGraphitesOwnShapes() throws {
        let dashed = ImportedShape(kind: .rectangle, start: CGPoint(x: 50, y: 60), end: CGPoint(x: 150, y: 110),
                                   appearance: ImportedShape.Appearance(lineColor: Self.red, lineWidth: 4, fillColor: Self.green, dashLengths: [6, 3]))
        let oval = ImportedShape(kind: .oval, start: CGPoint(x: 200, y: 200), end: CGPoint(x: 260, y: 240), lineColor: Self.blue, lineWidth: 2)
        let line = ImportedShape(kind: .line, start: CGPoint(x: 20, y: 300), end: CGPoint(x: 220, y: 350), lineColor: Self.blue, lineWidth: 3)
        let (page, writing) = try write(objectsUnderInk: [.shape(dashed), .shape(oval), .shape(line)])
        XCTAssertEqual(page.annotations.map(\.type), ["Square", "Circle", "Line"])
        let shapes = page.annotations.compactMap(PDFShape.init(annotation:))
        XCTAssertEqual(shapes.map(\.kind), [.rectangle, .oval, .line])

        // The middle of the border is at 50 to 150 and 60 to 110 from the top, so its outer edge is 2 points farther out.
        assertRectangle(shapes[0].boxRectangle, CGRect(x: 48, y: 288, width: 104, height: 54))
        XCTAssertEqual(shapes[0].lineWidth, 4, accuracy: 0.001)
        XCTAssertEqual(shapes[0].borderColor, PDFTextColor(red: 1, green: 0, blue: 0))
        XCTAssertEqual(shapes[0].fillColor, PDFTextColor(red: 0, green: 1, blue: 0))
        XCTAssertEqual(shapes[0].dashLengths, [6, 3])
        assertRectangle(shapes[1].boxRectangle, CGRect(x: 199, y: 159, width: 62, height: 42))
        XCTAssertNil(shapes[1].fillColor)
        XCTAssertEqual(shapes[2].start.x, 20, accuracy: 0.01)
        XCTAssertEqual(shapes[2].start.y, 100, accuracy: 0.01)
        XCTAssertEqual(shapes[2].end.x, 220, accuracy: 0.01)
        XCTAssertEqual(shapes[2].end.y, 50, accuracy: 0.01)
        XCTAssertEqual(shapes[2].lineWidth, 3, accuracy: 0.001)

        let contents = try XCTUnwrap(writing.pageReports.first?.written)
        XCTAssertEqual(contents.shapeCount, 3)
        XCTAssertEqual(contents.pictureCount, 0)
        XCTAssertEqual(contents.strokeCount, 0)
    }

    func testASeeThroughFillKeepsItsOpacityAndABoxWithoutABorderShowsNone() throws {
        let paleGreen = NotebookImportColor(red: 0, green: 1, blue: 0, alpha: 0.25)
        let fill = ImportedShape(kind: .rectangle, start: CGPoint(x: 50, y: 60), end: CGPoint(x: 150, y: 160), lineColor: paleGreen, lineWidth: 0,
                                 fillColor: paleGreen)
        let (page, _) = try write(objectsUnderInk: [.shape(fill)])
        let annotation = try XCTUnwrap(page.annotations.first)
        XCTAssertEqual(PDFShapeOpacity(of: annotation).inside, 0.25, accuracy: 0.01)
        let pixels = try Pixels(of: page)
        assertColor(pixels.color(at: CGPoint(x: 100, y: 110)), [191, 255, 191], "a quarter of green on white paper")
        assertColor(pixels.color(at: CGPoint(x: 51, y: 110)), [191, 255, 191], "no darker edge")
        assertColor(pixels.color(at: CGPoint(x: 47, y: 110)), [255, 255, 255], "outside the box")
    }

    func testABorderIsDrawnOnBothSidesOfTheMiddleTheSourceStores() throws {
        let rectangle = ImportedShape(kind: .rectangle, start: CGPoint(x: 50, y: 60), end: CGPoint(x: 150, y: 160), lineColor: Self.red, lineWidth: 10)
        let pixels = try Pixels(of: try write(objectsUnderInk: [.shape(rectangle)]).page)
        assertColor(pixels.color(at: CGPoint(x: 46.5, y: 110)), [255, 0, 0], "the outer half of the border")
        assertColor(pixels.color(at: CGPoint(x: 53.5, y: 110)), [255, 0, 0], "the inner half of the border")
        assertColor(pixels.color(at: CGPoint(x: 43.5, y: 110)), [255, 255, 255], "outside the border")
        assertColor(pixels.color(at: CGPoint(x: 57, y: 110)), [255, 255, 255], "inside the border")
    }

    // MARK: Stacking

    func testObjectsGoUnderTheInkAndOverItInThePlansOrder() throws {
        let covering = ImportedShape(kind: .rectangle, start: CGPoint(x: 100, y: 100), end: CGPoint(x: 140, y: 140), lineColor: Self.green, lineWidth: 0,
                                     fillColor: Self.green)
        let covered = ImportedShape(kind: .rectangle, start: CGPoint(x: 20, y: 100), end: CGPoint(x: 60, y: 140), lineColor: Self.green, lineWidth: 0,
                                    fillColor: Self.green)
        let stroke = ImportedStroke(ink: .monoline, color: Self.red, samples: stride(from: 10.0, through: 280, by: 2).map { place in
            ImportedStrokeSample(location: CGPoint(x: place, y: 120), width: 8, force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }, outline: nil)
        let (page, writing) = try write(strokes: [stroke], objectsUnderInk: [.shape(covered), .picture(picture(at: 200))],
                                        objectsOverInk: [.picture(picture(at: 240)), .shape(covering)])
        XCTAssertEqual(page.annotations.map(\.type), ["Square", "Stamp", "Ink", "Stamp", "Square"])
        XCTAssertEqual(PDFPageManager.pictures(on: page).count, 2, "Both are Graphite pictures.")
        let contents = try XCTUnwrap(writing.pageReports.first?.written)
        XCTAssertEqual([contents.strokeCount, contents.pictureCount, contents.shapeCount], [1, 2, 2])
        let pixels = try Pixels(of: page)
        assertColor(pixels.color(at: CGPoint(x: 40, y: 120)), [255, 0, 0], "ink over the shape under it")
        assertColor(pixels.color(at: CGPoint(x: 215, y: 120)), [255, 0, 0], "ink over the picture under it")
        assertColor(pixels.color(at: CGPoint(x: 120, y: 120)), [0, 255, 0], "the shape over the ink")
        assertColor(pixels.color(at: CGPoint(x: 255, y: 120)), [0, 0, 255], "the picture over the ink")
    }

    func testAPictureOverTheInkWithoutItsFileIsCountedWithTheOthers() throws {
        let damaged = OnePicture(imageData: Data("not a picture".utf8))
        let (page, writing) = try write(objectsUnderInk: [.picture(picture(at: 20))], objectsOverInk: [.picture(picture(at: 80))], files: damaged)
        XCTAssertEqual(page.annotations.count, 0)
        let report = try XCTUnwrap(writing.pageReports.first)
        XCTAssertEqual(report.written?.pictureCount, 0)
        XCTAssertEqual(report.entries, [.picturesNotDecodable(count: 2)])
    }

    /// A picture between strokes that cannot be read is reported once, as unreadable, and not as moved under or over the ink.
    func testADamagedPictureBetweenStrokesIsNotAlsoCountedAsStacked() throws {
        let damaged = OnePicture(imageData: Data("not a picture".utf8))
        let filled = ImportedPageObject.shape(ImportedShape(kind: .rectangle, start: CGPoint(x: 20, y: 200), end: CGPoint(x: 60, y: 240),
                                                            lineColor: Self.green, lineWidth: 0, fillColor: Self.green))
        let plan = ImportedPagePlan(sourcePageNumber: 1, sizeInPoints: Self.pageSize, background: .plainColor(Self.green), strokes: [],
                                    objectsUnderInk: [.picture(picture(at: 20)), .picture(picture(at: 60))],
                                    objectsOverInk: [filled, .picture(picture(at: 100))],
                                    countedPositionsUnderInk: [1], countedPositionsOverInk: [0, 1],
                                    report: [.stackedUnderInk(kind: .picture, count: 1), .stackedOverInk(kind: .shape, count: 1),
                                             .stackedOverInk(kind: .picture, count: 1)])
        let writing = try write(plan, files: damaged).writing
        XCTAssertEqual(writing.pageReports.first?.entries, [.stackedOverInk(kind: .shape, count: 1), .picturesNotDecodable(count: 3)])
    }

    func testOnlyTheCountedPicturesLeftOutAreTakenFromTheStackingCount() {
        let plan = ImportedPagePlan(sourcePageNumber: 1, sizeInPoints: Self.pageSize, background: .plainColor(Self.green), strokes: [],
                                    objectsUnderInk: [20, 60, 100].map { left in .picture(picture(at: left)) }, countedPositionsUnderInk: [0, 1],
                                    report: [.stackedUnderInk(kind: .picture, count: 2)])
        var placed = ImportedPageObjects.Placed()
        placed.picturesLeftOut.missingFileCount = 2
        placed.leftOutPositionsUnderInk = [1, 2]
        placed.leftOutPositionsOverInk = [0]
        XCTAssertEqual(ImportedPageObjects.report(of: plan, placed: placed),
                       [.stackedUnderInk(kind: .picture, count: 1), .pictureFilesMissing(count: 2)])
    }

    func testPolygonsAndPolylinesComeBackFromTheSavedFileWithTheirCorners() throws {
        let corners = [CGPoint(x: 50, y: 60), CGPoint(x: 150, y: 60), CGPoint(x: 100, y: 160)]
        let triangle = ImportedShape(vertices: corners, isClosed: true,
                                     appearance: ImportedShape.Appearance(lineColor: Self.red, lineWidth: 4, fillColor: Self.green))
        let open = ImportedShape(vertices: corners, isClosed: false,
                                 appearance: ImportedShape.Appearance(lineColor: Self.blue, lineWidth: 2, dashLengths: [6, 3]))
        let (page, writing) = try write(objectsUnderInk: [.shape(triangle), .shape(open)])
        XCTAssertEqual(page.annotations.map(\.type), ["Polygon", "PolyLine"])
        let shapes = page.annotations.compactMap(PDFShape.init(annotation:))
        XCTAssertEqual(shapes.map(\.kind), [.polygon, .polyline])
        // Page space counts upward from the bottom of the 400 point page.
        let inPageSpace = [CGPoint(x: 50, y: 340), CGPoint(x: 150, y: 340), CGPoint(x: 100, y: 240)]
        XCTAssertEqual(shapes.map(\.vertices), [inPageSpace, inPageSpace])
        XCTAssertEqual(shapes.map(\.fillColor), [PDFTextColor(red: 0, green: 1, blue: 0), nil])
        XCTAssertEqual(shapes.map(\.dashLengths), [[], [6, 3]])
        XCTAssertEqual(writing.pageReports.first?.written?.shapeCount, 2)
        assertColor(try Pixels(of: page).color(at: CGPoint(x: 100, y: 90)), [0, 255, 0], "the triangle's fill")
    }

    func testTextBoxesKeepTheirPlaceAmongPicturesAndShapesAndUnderTheInk() throws {
        let textBox = ImportedTextBox(content: .runs([ImportedTextRun(text: "Note", font: .family("Helvetica"), sizeInPoints: 12, color: Self.blue,
                                                                      isUnderlined: false, link: nil)]),
                                      origin: CGPoint(x: 20, y: 100), width: 100, height: 40, rotationRadiansClockwise: 0, padding: 4,
                                      fillColor: Self.green)
        let shape = ImportedShape(kind: .rectangle, start: CGPoint(x: 40, y: 110), end: CGPoint(x: 90, y: 130), lineColor: Self.blue, lineWidth: 2)
        let samples = [10.0, 140.0].map { x in
            ImportedStrokeSample(location: CGPoint(x: x, y: 120), width: 6, force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }
        let stroke = ImportedStroke(ink: .monoline, color: Self.red, samples: samples, outline: nil)
        let (under, _) = try write(strokes: [stroke], objectsUnderInk: [.textBox(textBox), .shape(shape)])
        XCTAssertEqual(under.annotations.map(\.type), ["FreeText", "Square", "Ink"], "A first stroke does not slip under the box it was written on.")
        assertColor(try Pixels(of: under).color(at: CGPoint(x: 100, y: 120)), [255, 0, 0], "the writing over the note")
        let (over, _) = try write(strokes: [stroke], objectsUnderInk: [.shape(shape)], objectsOverInk: [.textBox(textBox), .shape(shape)])
        XCTAssertEqual(over.annotations.map(\.type), ["Square", "Ink", "FreeText", "Square"], "The source drew the shape over the note.")
    }

    // MARK: Helpers

    /// 30 points square, its top at 105.
    private func picture(at left: Double) -> ImportedPicture {
        guard let path = NotebookArchivePath(validating: "Images/blue.png") else { preconditionFailure("not a safe archive path") }
        return ImportedPicture(file: ImportedSourceFile(path: path), frame: CGRect(x: left, y: 105, width: 30, height: 30), rotationRadiansClockwise: 0,
                               cropRectangleInPixels: nil, isFlippedHorizontally: false, isFlippedVertically: false)
    }

    private func bluePictureData() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 30, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 30, height: 30))
        return try ImageEncoding.pngData(from: try XCTUnwrap(context.makeImage()))
    }

    private func write(strokes: [ImportedStroke] = [], objectsUnderInk: [ImportedPageObject] = [], objectsOverInk: [ImportedPageObject] = [],
                       files: OnePicture? = nil) throws -> (page: PDFPage, writing: NotebookImportWriting) {
        let plan = ImportedPagePlan(sourcePageNumber: 1, sizeInPoints: Self.pageSize,
                                    background: .plainColor(NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1)), strokes: strokes,
                                    objectsUnderInk: objectsUnderInk, objectsOverInk: objectsOverInk, report: [])
        return try write(plan, files: files)
    }

    private func write(_ plan: ImportedPagePlan, files: OnePicture?) throws -> (page: PDFPage, writing: NotebookImportWriting) {
        let vault = try TemporaryVault.make(prefix: "NotebookImportShapeWriter", for: self)
        let destination = vault.location(of: "Shapes.pdf")
        let writing = try NotebookImportWriter(fileWriter: AtomicFileWriter()).write(
            sourcePageCount: 1, outcomeForPage: { _ in .planned(plan) }, outline: [], sourceFiles: try files ?? OnePicture(imageData: bluePictureData()),
            strokeCreationDate: Date(timeIntervalSinceReferenceDate: 0), to: destination)
        return (try XCTUnwrap(PDFDocument(url: destination)?.page(at: 0)), writing)
    }

    private func assertRectangle(_ rectangle: CGRect, _ expected: CGRect, line: UInt = #line) {
        XCTAssertEqual(rectangle.minX, expected.minX, accuracy: 0.01, line: line)
        XCTAssertEqual(rectangle.minY, expected.minY, accuracy: 0.01, line: line)
        XCTAssertEqual(rectangle.width, expected.width, accuracy: 0.01, line: line)
        XCTAssertEqual(rectangle.height, expected.height, accuracy: 0.01, line: line)
    }

    private func assertColor(_ drawnColor: [Int], _ expected: [Int], _ message: String, line: UInt = #line) {
        for (drawnComponent, expectedComponent) in zip(drawnColor, expected) {
            XCTAssertEqual(drawnComponent, expectedComponent, accuracy: 20, "\(message): \(drawnColor)", line: line)
        }
    }

    /// The page with its annotations, drawn at two pixels a point.
    private struct Pixels {
        private static let scale = 2
        private let bytes: [UInt8]
        private let width: Int

        init(of page: PDFPage) throws {
            let bounds = page.bounds(for: .cropBox)
            let width = Int(bounds.width) * Self.scale, height = Int(bounds.height) * Self.scale
            var bytes = [UInt8](repeating: 255, count: width * height * 4)
            try bytes.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                                      space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.scaleBy(x: CGFloat(Self.scale), y: CGFloat(Self.scale))
                page.draw(with: .cropBox, to: context)
            }
            self.bytes = bytes
            self.width = width
        }

        /// The colour at a point from the page's top-left corner, as 0 to 255 sRGB.
        func color(at point: CGPoint) -> [Int] {
            let offset = (Int(point.y * Double(Self.scale)) * width + Int(point.x * Double(Self.scale))) * 4
            return (0..<3).map { component in Int(bytes[offset + component]) }
        }
    }
}
