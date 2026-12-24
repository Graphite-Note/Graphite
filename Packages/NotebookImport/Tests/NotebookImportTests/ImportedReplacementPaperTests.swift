/**
 * File: ImportedReplacementPaperTests.swift
 * -----------------------------------------
 * Layer: Tests
 * Description: Tests the colour of the plain paper that replaces a background a page cannot have: the recorded paper,
 *              else white, and dark paper under light ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 24/12/2026
 */
import CoreGraphics
import XCTest
@testable import NotebookImport

final class ImportedReplacementPaperTests: XCTestCase {
    private static let white = NotebookImportColor(red: 1, green: 1, blue: 1, alpha: 1)
    private static let black = NotebookImportColor(red: 0, green: 0, blue: 0, alpha: 1)
    private static let darkBlue = NotebookImportColor(red: 0.1, green: 0.2, blue: 0.6, alpha: 1)
    private static let paleYellow = NotebookImportColor(red: 1, green: 0.95, blue: 0.7, alpha: 1)

    private static func stroke(_ color: NotebookImportColor, length: Double, y: Double = 10, ink: ImportedStroke.Ink = .pen) -> ImportedStroke {
        let samples = [CGPoint(x: 10, y: y), CGPoint(x: 10 + length, y: y)].map { location in
            ImportedStrokeSample(location: location, width: 2, force: nil, azimuthRadians: nil, altitudeRadians: nil)
        }
        return ImportedStroke(ink: ink, color: color, samples: samples, outline: nil)
    }

    private static func textBox(_ color: NotebookImportColor, fillColor: NotebookImportColor? = nil) -> ImportedTextBox {
        let run = ImportedTextRun(text: "Second law", font: .family("Georgia"), sizeInPoints: 12, color: color, isUnderlined: false, link: nil)
        return ImportedTextBox(content: .runs([run]), origin: .zero, width: 200, height: nil, rotationRadiansClockwise: 0, padding: 0, fillColor: fillColor)
    }

    private static func paperColor(recorded: NotebookImportColor? = nil, strokes: [ImportedStroke] = [], pictures: [ImportedPicture] = [],
                                   shapes: [ImportedShape] = [], textBoxes: [ImportedTextBox] = []) -> NotebookImportColor {
        ImportedReplacementPaper.color(recordedPaperColor: recorded, strokes: strokes, objects: pictures.map(ImportedPageObject.picture)
            + shapes.map(ImportedPageObject.shape) + textBoxes.map(ImportedPageObject.textBox), flowingText: [])
    }

    func testAPageWithDarkInkOrNoInkIsWhite() {
        XCTAssertEqual(Self.paperColor(), Self.white)
        XCTAssertEqual(Self.paperColor(strokes: [Self.stroke(Self.darkBlue, length: 100)]), Self.white)
    }

    func testAPageWhoseInkIsMostlyLightIsDark() {
        XCTAssertEqual(Self.paperColor(strokes: [Self.stroke(Self.white, length: 100)]), Self.black)
        XCTAssertEqual(Self.paperColor(strokes: [Self.stroke(Self.paleYellow, length: 100), Self.stroke(Self.darkBlue, length: 30)]), Self.black)
    }

    func testALittleLightInkAmongDarkInkLeavesThePageWhite() {
        let strokes = [Self.stroke(Self.white, length: 5), Self.stroke(Self.white, length: 5), Self.stroke(Self.black, length: 100)]
        XCTAssertEqual(Self.paperColor(strokes: strokes), Self.white)
    }

    func testTheRecordedPaperIsKeptWhereTheInkShowsOnIt() {
        XCTAssertEqual(Self.paperColor(recorded: Self.black), Self.black)
        XCTAssertEqual(Self.paperColor(recorded: Self.paleYellow, strokes: [Self.stroke(Self.darkBlue, length: 100)]), Self.paleYellow)
    }

    func testTheRecordedPaperGivesWayToInkThatWouldNotShowOnIt() {
        XCTAssertEqual(Self.paperColor(recorded: Self.black, strokes: [Self.stroke(Self.black, length: 100)]), Self.white)
        XCTAssertEqual(Self.paperColor(recorded: Self.white, strokes: [Self.stroke(Self.white, length: 100)]), Self.black)
    }

    func testAHighlighterAloneLeavesThePageWhite() {
        XCTAssertEqual(Self.paperColor(strokes: [Self.stroke(Self.paleYellow, length: 300, ink: .highlighter)]), Self.white)
    }

    func testLightInkOverAPictureLeavesThePageWhite() throws {
        // The strokes run from (10, 10) to (110, 10).
        let file = ImportedSourceFile(path: try XCTUnwrap(NotebookArchivePath(validating: "attachments/photo")))
        func picture(_ frame: CGRect, turnedBy angle: Double = 0) -> ImportedPicture {
            ImportedPicture(file: file, frame: frame, rotationRadiansClockwise: angle, cropRectangleInPixels: nil, isFlippedHorizontally: false,
                            isFlippedVertically: false)
        }
        let strokes = [Self.stroke(Self.white, length: 100), Self.stroke(Self.black, length: 60, y: 300)]
        XCTAssertEqual(Self.paperColor(strokes: strokes), Self.black)
        XCTAssertEqual(Self.paperColor(strokes: strokes, pictures: [picture(CGRect(x: 0, y: 0, width: 200, height: 200))]), Self.white)
        XCTAssertEqual(Self.paperColor(strokes: strokes, pictures: [picture(CGRect(x: 0, y: 20, width: 200, height: 200))]), Self.black)
        // Upright, the picture is under the middle of the stroke alone; turned a quarter about its center it lies under it all.
        let narrowFrame = CGRect(x: 50, y: -70, width: 20, height: 160)
        XCTAssertEqual(Self.paperColor(strokes: strokes, pictures: [picture(narrowFrame)]), Self.black)
        XCTAssertEqual(Self.paperColor(strokes: strokes, pictures: [picture(narrowFrame, turnedBy: .pi / 2)]), Self.white)
    }

    func testLightOutlinesOfEditableShapesGetDarkPaperUnlessTheShapeHasAFill() {
        for kind in ImportedShape.Kind.allCases {
            let outline = ImportedShape(kind: kind, start: .zero, end: CGPoint(x: 100, y: 50), lineColor: Self.white, lineWidth: 2)
            XCTAssertEqual(Self.paperColor(shapes: [outline]), Self.black, "\(kind)")
        }
        let filled = ImportedShape(kind: .rectangle, start: .zero, end: CGPoint(x: 100, y: 50), lineColor: Self.white, lineWidth: 2, fillColor: Self.darkBlue)
        XCTAssertEqual(Self.paperColor(shapes: [filled]), Self.white)
        let withoutBorder = ImportedShape(kind: .oval, start: .zero, end: CGPoint(x: 100, y: 50), lineColor: Self.white, lineWidth: 0)
        XCTAssertEqual(Self.paperColor(shapes: [withoutBorder]), Self.white)
    }

    func testLightTypedTextGetsDarkPaperUnlessItsBoxHasAFill() {
        XCTAssertEqual(Self.paperColor(textBoxes: [Self.textBox(Self.white)]), Self.black)
        XCTAssertEqual(Self.paperColor(textBoxes: [Self.textBox(Self.white, fillColor: Self.darkBlue)]), Self.white)
    }
}
