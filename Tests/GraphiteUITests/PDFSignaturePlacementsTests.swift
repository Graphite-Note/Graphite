/**
 * File: PDFSignaturePlacementsTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: The signatures among the ink of a page, told from handwriting by the date their strokes share.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

import CoreGraphics
import Foundation
import PencilKit
import XCTest
@testable import GraphiteUI

final class PDFSignaturePlacementsTests: XCTestCase {
    /// A stroke of samples spaced as a pointer's are, unevenly.
    private func stroke(from start: CGPoint, to end: CGPoint, seconds: TimeInterval) -> PKStroke {
        let points = (0...10).map { index in
            let part = CGFloat(index) / 10
            return PKStrokePoint(location: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part),
                                 timeOffset: Double(index) * 0.017 + Double(index % 3) * 0.002, size: CGSize(width: 2, height: 2), opacity: 1, force: 1,
                                 azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: seconds)))
    }

    private func dates(_ strokes: [PKStroke], known: [Date] = []) -> [TimeInterval] {
        PDFSignatureInk.placementDates(in: PKDrawing(strokes: strokes), knownDates: known).map(\.timeIntervalSince1970)
    }

    func testStrokesOfOneDateAreASignatureAndHandwritingIsNone() {
        let handwriting = (0..<5).map { index in stroke(from: CGPoint(x: index * 20, y: 0), to: CGPoint(x: index * 20 + 10, y: 15 + index), seconds: Double(index)) }
        XCTAssertEqual(dates(handwriting), [])
        let signature = [stroke(from: .zero, to: CGPoint(x: 100, y: 20), seconds: 50), stroke(from: CGPoint(x: 10, y: 30), to: CGPoint(x: 40, y: 30), seconds: 50)]
        let earlierSignature = [stroke(from: .zero, to: CGPoint(x: 90, y: 5), seconds: 20), stroke(from: .zero, to: CGPoint(x: 10, y: 60), seconds: 20)]
        XCTAssertEqual(dates(handwriting + signature), [50])
        XCTAssertEqual(dates(signature + handwriting + earlierSignature), [50, 20], "In the order they lie on the page.")
    }

    /// The pixel eraser leaves pieces of a stroke, and Duplicate a copy of it, all with the stroke's date.
    func testPiecesAndCopiesOfOneHandwrittenStrokeAreNoSignature() {
        let original = stroke(from: .zero, to: CGPoint(x: 100, y: 20), seconds: 50)
        let copy = stroke(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 110, y: 30), seconds: 50)
        XCTAssertEqual(dates([original, original, copy]), [])
    }

    func testASignatureOfOneStrokeIsToldByItsDateWhereItIsKnown() {
        let single = stroke(from: .zero, to: CGPoint(x: 100, y: 20), seconds: 50)
        XCTAssertEqual(dates([single]), [])
        XCTAssertEqual(dates([single], known: [Date(timeIntervalSince1970: 50.0002)]), [50], "A date read back from the file is off by a little.")
        XCTAssertEqual(dates([single], known: [Date(timeIntervalSince1970: 51)]), [])
    }

    /// An imported notebook's page of handwriting, its samples 8 milliseconds apart, had one date until December 2026.
    func testAnImportedPageOfHandwritingIsNoSignature() {
        let imported = (1...4).map { index in
            let points = (0...10).map { sample in
                PKStrokePoint(location: CGPoint(x: sample * index, y: index * 20), timeOffset: Double(sample) * 0.008, size: CGSize(width: 2, height: 2),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 7)))
        }
        XCTAssertEqual(dates(imported), [])
    }
}
