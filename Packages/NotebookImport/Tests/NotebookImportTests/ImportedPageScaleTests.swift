/**
 * File: ImportedPageScaleTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Tests the size given to a page PDF does not allow, and that ink, pictures and text boxes are scaled with
 *              the page.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
import CoreGraphics
import XCTest
@testable import NotebookImport

final class ImportedPageScaleTests: XCTestCase {
    private static let accuracy = 1e-6
    private static let ink = NotebookImportColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1)

    private func assertScale(_ sourceSize: CGSize, factor: Double, pageSize: CGSize, line: UInt = #line) {
        let scale = ImportedPageScale(fitting: sourceSize)
        XCTAssertEqual(scale.factor, factor, accuracy: Self.accuracy, "\(sourceSize)", line: line)
        XCTAssertEqual(scale.pageSize.width, pageSize.width, accuracy: Self.accuracy, "\(sourceSize)", line: line)
        XCTAssertEqual(scale.pageSize.height, pageSize.height, accuracy: Self.accuracy, "\(sourceSize)", line: line)
    }

    func testAPageOfAnAllowedSizeIsLeftAsItIs() {
        for size in [CGSize(width: 595.2756, height: 842.7541), CGSize(width: 3, height: 14_400)] {
            XCTAssertEqual(ImportedPageScale(fitting: size).factor, 1)
            XCTAssertEqual(ImportedPageScale(fitting: size).pageSize, size)
        }
    }

    func testAPageKeepsItsShapeWhenItIsBroughtIntoTheAllowedRange() {
        assertScale(CGSize(width: 28_800, height: 7200), factor: 0.5, pageSize: CGSize(width: 14_400, height: 3600))
        assertScale(CGSize(width: 1.5, height: 2), factor: 2, pageSize: CGSize(width: 3, height: 4))
    }

    func testAPageTooLongAndThinGetsRoomAcrossAndKeepsItsInksShape() {
        assertScale(CGSize(width: 28_800, height: 2), factor: 0.5, pageSize: CGSize(width: 14_400, height: 3))
        assertScale(CGSize(width: 1, height: 14_400), factor: 1, pageSize: CGSize(width: 3, height: 14_400))
    }

    func testEverythingOnThePageIsScaledWithIt() {
        let scale = ImportedPageScale(fitting: CGSize(width: 28_800, height: 14_400))
        let sample = ImportedStrokeSample(location: CGPoint(x: 100, y: 200), width: 4, force: 0.7, azimuthRadians: 1, altitudeRadians: 0.5)
        let stroke = ImportedStroke(ink: .fountainPen, color: Self.ink, samples: [sample], outline: [[CGPoint(x: 98, y: 198), CGPoint(x: 102, y: 202)]])
        XCTAssertEqual(scale.stroke(stroke), ImportedStroke(ink: .fountainPen, color: Self.ink, samples: [
            ImportedStrokeSample(location: CGPoint(x: 50, y: 100), width: 2, force: 0.7, azimuthRadians: 1, altitudeRadians: 0.5)
        ], outline: [[CGPoint(x: 49, y: 99), CGPoint(x: 51, y: 101)]]))

        let file = ImportedSourceFile(path: .fixture("attachments/PICTURE-1"))
        let crop = CGRect(x: 5, y: 6, width: 70, height: 80)
        let picture = ImportedPicture(file: file, frame: CGRect(x: 10, y: 20, width: 300, height: 400), rotationRadiansClockwise: 0.3,
                                      cropRectangleInPixels: crop, isFlippedHorizontally: true, isFlippedVertically: false)
        XCTAssertEqual(scale.picture(picture), ImportedPicture(file: file, frame: CGRect(x: 5, y: 10, width: 150, height: 200), rotationRadiansClockwise: 0.3,
                                                               cropRectangleInPixels: crop, isFlippedHorizontally: true, isFlippedVertically: false))

        let shape = ImportedShape(kind: .rectangle, start: CGPoint(x: 10, y: 20), end: CGPoint(x: 110, y: 220), appearance: ImportedShape.Appearance(
            lineColor: Self.ink, lineWidth: 4, fillColor: Self.ink, dashLengths: [6, 2]))
        XCTAssertEqual(scale.shape(shape), ImportedShape(kind: .rectangle, start: CGPoint(x: 5, y: 10), end: CGPoint(x: 55, y: 110),
                                                         appearance: ImportedShape.Appearance(lineColor: Self.ink, lineWidth: 2, fillColor: Self.ink,
                                                                                              dashLengths: [3, 1])))
        let triangle = ImportedShape(vertices: [CGPoint(x: 10, y: 20), CGPoint(x: 110, y: 20), CGPoint(x: 60, y: 90)], isClosed: true,
                                     appearance: ImportedShape.Appearance(lineColor: Self.ink, lineWidth: 4))
        XCTAssertEqual(scale.shape(triangle).vertices, [CGPoint(x: 5, y: 10), CGPoint(x: 55, y: 10), CGPoint(x: 30, y: 45)])
        XCTAssertEqual(scale.shape(triangle).kind, .polygon)
        let tallBox = ImportedTextBox(content: .runs([]), origin: .zero, width: 200, height: nil, rotationRadiansClockwise: 0, padding: 0,
                                      fillColor: nil, heightInSource: 80)
        XCTAssertEqual(scale.textBox(tallBox).heightInSource, 40)
        XCTAssertEqual(scale.tape(ImportedTape(start: CGPoint(x: 0, y: 30), end: CGPoint(x: 90, y: 30), thickness: 16, color: Self.ink)),
                       ImportedTape(start: CGPoint(x: 0, y: 15), end: CGPoint(x: 45, y: 15), thickness: 8, color: Self.ink))

        func textBox(_ content: ImportedTextContent, lengthFactor: Double) -> ImportedTextBox {
            ImportedTextBox(content: content, origin: CGPoint(x: 40 * lengthFactor, y: 60 * lengthFactor), width: 200 * lengthFactor, height: nil,
                            rotationRadiansClockwise: 0.2, padding: 10 * lengthFactor, fillColor: Self.ink)
        }
        func runs(sizeInPoints: Double) -> ImportedTextContent {
            .runs([ImportedTextRun(text: "Title", font: .family("Georgia"), sizeInPoints: sizeInPoints, color: Self.ink, isUnderlined: true, link: nil)])
        }
        XCTAssertEqual(scale.textBox(textBox(runs(sizeInPoints: 24), lengthFactor: 1)), textBox(runs(sizeInPoints: 12), lengthFactor: 0.5))
        XCTAssertEqual(scale.textBox(textBox(.rtf("{\\rtf1 Title}", pointsPerUnit: 0.5), lengthFactor: 1)),
                       textBox(.rtf("{\\rtf1 Title}", pointsPerUnit: 0.25), lengthFactor: 0.5))
    }
}
