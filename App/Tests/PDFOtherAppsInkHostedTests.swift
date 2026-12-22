/**
 * File: PDFOtherAppsInkHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: On the iPad, a page with Graphite's own ink under its canvas and a long run of another app's strokes after
 *              it shows the run's picture alone in the page's overlay: the canvas shows Graphite's group, whose picture
 *              stays hidden. On a page turned by a quarter the picture lies over the page as shown.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 21/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteCore
@testable import GraphiteApple
@testable import GraphiteUI

/// Ink another app wrote (Apple's Markup writes one `/Ink` annotation a stroke) has no Graphite group; a long run of it is
/// shown as its first stroke, which the page's overlay draws (`PDFShownInkCombining`, Docs/Memory-and-speed-iPad-todo.md
/// section 8). The overlay showed every combined picture of a page or none, by whether any of their strokes showed, so
/// with the run shown it would have shown Graphite's group under its canvas too, translucent ink drawn twice.
@MainActor
final class PDFOtherAppsInkHostedTests: XCTestCase {
    private static let graphiteStrokeCount = 100
    private static let otherAppsStrokeCount = 200
    private var temporaryLocations: [URL] = []
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        temporaryLocations = []
    }

    func testTheOverlayShowsTheRunsPictureAndNotTheGroupUnderTheCanvas() async throws {
        let location = hostedTemporaryLocation(named: "OtherAppsInk").appendingPathExtension("pdf")
        temporaryLocations.append(location)
        try DenseHandwritingNotebook.write(pageCount: 1, strokesPerPage: Self.graphiteStrokeCount, otherAppsStrokesPerPage: Self.otherAppsStrokeCount,
                                           to: location)
        let session = try await PDFSession.open(location)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let holders = page.annotations.filter { annotation in annotation.combinedInkGroup != nil }
        XCTAssertEqual(holders.count, 2, "Graphite's group and the other app's run are each one annotation.")
        let runHolder = try XCTUnwrap(holders.first { annotation in annotation.combinedInkGroup?.otherAppsInk != nil })

        let pdfView = try await show(session)
        let coordinator = try XCTUnwrap(pdfView.annotationCoordinator)
        try await waitUntil("the page's canvas shows Graphite's ink and the pictures are drawn") {
            guard let canvas = coordinator.canvasesByPage[ObjectIdentifier(page)], !canvas.isRestoringStoredInk, !canvas.keepsInkAnnotationsUntilDrawn,
                  canvas.drawing.strokes.count == Self.graphiteStrokeCount else { return false }
            return coordinator.combinedInkPictures?.pagesWithPictures.contains { shownPage in shownPage === page } == true
                && canvas.overlayView?.shownCombinedInk.isEmpty == false
        }
        let overlay = try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(page)]?.overlayView)
        XCTAssertFalse(holders.first { annotation in annotation !== runHolder }?.shouldDisplay ?? true, "Graphite's group is hidden under its canvas.")
        XCTAssertTrue(runHolder.shouldDisplay)
        let runPicture = try XCTUnwrap(runHolder.combinedInkGroup?.picture?.image)
        XCTAssertEqual(overlay.shownCombinedInk.count, 1, "Only the run's picture shows.")
        XCTAssertTrue(overlay.shownCombinedInk.first === runPicture)
    }

    /// PDFKit turns the overlay with its page, so the picture, drawn of the page as shown, was turned twice and squeezed
    /// on a page turned by a quarter.
    func testTheRunsPictureLiesOverThePageAsShownOnATurnedPage() async throws {
        let location = hostedTemporaryLocation(named: "TurnedInk").appendingPathExtension("pdf")
        temporaryLocations.append(location)
        try DenseHandwritingNotebook.write(pageCount: 1, strokesPerPage: 0, otherAppsStrokesPerPage: Self.otherAppsStrokeCount, to: location)
        let document = try XCTUnwrap(PDFDocument(url: location))
        try XCTUnwrap(document.page(at: 0)).rotation = 90
        XCTAssertTrue(document.write(to: location))
        let session = try await PDFSession.open(location)
        let page = try XCTUnwrap(session.document.page(at: 0))

        let pdfView = try await show(session)
        let coordinator = try XCTUnwrap(pdfView.annotationCoordinator)
        try await waitUntil("the run's picture is drawn") {
            coordinator.canvasesByPage[ObjectIdentifier(page)]?.overlayView?.shownCombinedInk.isEmpty == false
        }
        let overlay = try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(page)]?.overlayView)
        let pictureLayer = try XCTUnwrap(overlay.shownCombinedInkLayers.first)
        let rootLayer = try XCTUnwrap(pdfView.window?.layer)
        let topLeft = rootLayer.convert(CGPoint.zero, from: pictureLayer)
        let bottomRight = rootLayer.convert(CGPoint(x: pictureLayer.bounds.maxX, y: pictureLayer.bounds.maxY), from: pictureLayer)
        let pageInView = pdfView.convert(page.bounds(for: .cropBox), from: page)
        let pageInWindow = pdfView.convert(pageInView, to: nil)
        XCTAssertEqual(topLeft.x, pageInWindow.minX, accuracy: 1, "The picture's top left is the page's as shown.")
        XCTAssertEqual(topLeft.y, pageInWindow.minY, accuracy: 1)
        XCTAssertEqual(bottomRight.x, pageInWindow.maxX, accuracy: 1)
        XCTAssertEqual(bottomRight.y, pageInWindow.maxY, accuracy: 1)
        let picture = try XCTUnwrap(overlay.shownCombinedInk.first)
        XCTAssertEqual(CGFloat(picture.width) / CGFloat(picture.height), pictureLayer.bounds.width / pictureLayer.bounds.height, accuracy: 0.01,
                       "The picture keeps its shape.")
    }

    private func show(_ session: PDFSession) async throws -> GraphitePDFDisplayView {
        let controller = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
        try await waitUntil("the pane made the PDF's view") { (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator != nil }
        return try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
    }
}
#endif
