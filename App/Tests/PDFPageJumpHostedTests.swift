/**
 * File: PDFPageJumpHostedTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: Goes to pages of a PDF at several zooms in Graphite's own view.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 29/12/2026
 */

#if os(iOS)
import GraphiteCore
@testable import GraphiteUI
import PDFKit
import SwiftUI
import XCTest

@MainActor
final class PDFPageJumpHostedTests: XCTestCase {
    private var temporaryLocations: [URL] = []

    override func tearDown() async throws {
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) }
    }

    /// Zoomed in to three times on an iPhone, a jump to another page left the page on screen while the page number said
    /// the new one, and at twice the size it went to the page's right edge (HUNT-1249).
    func testAPageAskedForIsShownFromItsTopAtAnyZoom() async throws {
        for isWriting in [false, true] {
            let location = try makeHostedBlankNotebook(named: "PageJump\(isWriting ? "Writing" : "Reading")", pageCount: 6)
            temporaryLocations.append(location)
            let session = try await PDFSession.open(location)
            session.isWriting = isWriting
            let controller = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = scene.effectiveGeometry.coordinateSpace.bounds
            window.rootViewController = controller
            window.makeKeyAndVisible()
            defer { window.isHidden = true; window.rootViewController = nil }
            try await waitUntil { (session.pdfView as? GraphitePDFDisplayView)?.pagePlace != nil }
            let pdfView = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
            for zoom in [nil, 1, 2, 3, 5] as [CGFloat?] {
                if let zoom { pdfView.autoScales = false; pdfView.scaleFactor = zoom }
                try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 300)
                for pageIndex in [3, 5, 1, 0] {
                    let label = "page \(pageIndex) at zoom \(zoom.map { zoom in "\(zoom)" } ?? "to fit"), writing \(isWriting)"
                    let scrollView = try XCTUnwrap(pdfView.pagesScrollView)
                    let placeAcross = scrollView.contentOffset.x
                    session.go(to: pageIndex)
                    // PDFKit may lay its pages out once more after a jump.
                    try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 200)
                    let page = try XCTUnwrap(session.document.page(at: pageIndex))
                    XCTAssertTrue(pdfView.visiblePages.contains(page), "On screen, \(label)")
                    XCTAssertEqual(session.currentPageIndex, pageIndex, label)
                    XCTAssertEqual(scrollView.contentOffset.x, placeAcross, accuracy: 1, "As far across as before, \(label)")
                    let pageTop = scrollView.convert(pdfView.convert(page.bounds(for: .cropBox), from: page), from: pdfView).minY - scrollView.contentOffset.y
                    let isAtTheEnd = scrollView.contentOffset.y >= scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom - 1
                    if isAtTheEnd { XCTAssertGreaterThanOrEqual(pageTop, scrollView.adjustedContentInset.top - 1, "Its top is not above the screen, \(label)") }
                    else { XCTAssertEqual(pageTop, scrollView.adjustedContentInset.top, accuracy: 1, "From its top, \(label)") }
                }
            }
        }
    }
}
#endif
