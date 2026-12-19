/**
 * File: PDFAnnotationGradualReleaseTests.swift
 * --------------------------------------------
 * Layer: Tests
 * Description: Annotations handed to PDFAnnotationGradualRelease are all freed on the main thread, none when handed
 *              over and at most a turn's share between two looks at the run loop.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 19/12/2026
 */
import XCTest
import PDFKit
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PDFAnnotationGradualReleaseTests: XCTestCase {
    private final class WeakAnnotation {
        weak var annotation: PDFAnnotation?
        init(_ annotation: PDFAnnotation) { self.annotation = annotation }
    }

    func testAnnotationsAreFreedAFewHundredAtATimeUntilNoneIsLeft() {
        let annotationCount = 1_000
        var watched: [WeakAnnotation] = []
        func madeAnnotations() -> [PDFAnnotation] {
            (0..<annotationCount).map { index in
                let annotation = PDFAnnotation(bounds: CGRect(x: index, y: 0, width: 10, height: 10), forType: .ink, withProperties: nil)
                watched.append(WeakAnnotation(annotation))
                return annotation
            }
        }
        func aliveCount() -> Int { watched.count(where: { $0.annotation != nil }) }

        PDFAnnotationGradualRelease.release(madeAnnotations(), waitingWith: LiveApplicationClock())
        XCTAssertEqual(aliveCount(), annotationCount, "none is freed when handed over")

        var largestDrop = 0
        var looks = 0
        var alive = annotationCount
        let deadline = Date().addingTimeInterval(5)
        while alive > 0, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.001))
            let aliveNow = aliveCount()
            largestDrop = max(largestDrop, alive - aliveNow)
            alive = aliveNow
            looks += 1
        }
        XCTAssertEqual(alive, 0, "every annotation is freed")
        XCTAssertLessThanOrEqual(largestDrop, PDFAnnotationGradualRelease.annotationsPerTurn)
        XCTAssertGreaterThan(looks, annotationCount / PDFAnnotationGradualRelease.annotationsPerTurn)
    }
}
