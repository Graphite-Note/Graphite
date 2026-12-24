/**
 * File: InkReplayTestNotebook.swift
 * ---------------------------------
 * Layer: Tests
 * Description: A made-up PDF written on during a made-up recording, for tests of the replay
 *              on the Mac and hosted on the iPad and the iPhone.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import XCTest
import GraphiteApple
import GraphiteCore
#if canImport(GraphiteTestSupport)
import GraphiteTestSupport
#endif
@testable import GraphiteUI

/// Three pages: writing at 5 and 20 seconds of the recording and one stroke from before it on the first, none on the
/// second, writing at 12 and 40 seconds on the third. The audio file beside it holds no sound.
struct InkReplayTestNotebook {
    static let recordingStart = 700_000_000.0
    static let recordingSeconds = 60.0
    let location: URL

    @MainActor
    static func make(in vault: TemporaryVault, rotation: Int = 0) async throws -> InkReplayTestNotebook {
        let location = vault.location(of: "Optics.pdf")
        _ = try vault.writeFile("Optics - Lecture.m4a", text: "no sound")
        let blankPages = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 3)
        let document = try XCTUnwrap(PDFDocument(data: blankPages))
        for (pageIndex, strokes) in [0: [stroke(y: 100, at: 5), stroke(y: 200, at: nil), stroke(y: 300, at: 20)],
                                     2: [stroke(y: 100, at: 12), stroke(y: 200, at: 40)]] {
            let page = try XCTUnwrap(document.page(at: pageIndex))
            let link = PDFAnnotation(bounds: CGRect(x: 0, y: 0, width: 1, height: 1), forType: .link, withProperties: nil)
            link.url = URL(string: "obsidian://open?vault=Studies&file=Optics%20-%20Lecture.m4a")
            link.shouldDisplay = false
            link.setValue("{\"seconds\":\(recordingSeconds),\"start\":\(recordingStart)}", forAnnotationKey: PDFPageManager.inkRecordingKey)
            page.addAnnotation(link)
            let cropBox = page.bounds(for: .cropBox)
            var tracker = PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page))
            let update = tracker.update(for: PKDrawing(strokes: strokes), pageIndex: pageIndex,
                                        coordinates: try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size))
            try PDFPageManager.apply(.updateInk(update), to: document)
            page.rotation = rotation
        }
        try XCTUnwrap(document.dataRepresentation()).write(to: location)
        return InkReplayTestNotebook(location: location)
    }

    /// Wide strokes away from the page's middle, so a picture upside down, turned or mirrored does not match.
    static func stroke(y: Double, at seconds: Double?) -> PKStroke {
        let points = (0..<20).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: 60 + Double(pointIndex) * 8, y: y), timeOffset: Double(pointIndex) * 0.02, size: CGSize(width: 8, height: 8),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let date = seconds.map { seconds in recordingStart + seconds } ?? recordingStart - 10_000
        return PKStroke(ink: PKInk(.monoline, color: .black),
                        path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceReferenceDate: date)))
    }
}
