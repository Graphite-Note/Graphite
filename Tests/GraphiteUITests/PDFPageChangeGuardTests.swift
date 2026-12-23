/**
 * File: PDFPageChangeGuardTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: PDFKit's queue cannot read a document view's page views while a page is added or removed, and the pages
 *              are still laid out.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(macOS)
import PDFKit
import XCTest
@testable import GraphiteUI

/// Runs PDFKit's own document view on the Mac, whose PDFKit keeps the classes as the iPad's does. Without the guard,
/// `testAPageChangeHoldsTheLocksOfPDFKitsQueue` fails: nothing holds the locks while a page is added.
@MainActor
final class PDFPageChangeGuardTests: XCTestCase {
    /// Asks, from inside PDFKit's page change, whether another thread can take the locks. PDFKit asks for a new page's
    /// overlay before it puts the page's view in the dictionary.
    private final class LockProbe: NSObject, PDFPageOverlayViewProvider {
        var lockedObjects: [AnyObject] = []
        /// For each locked object, whether another thread got its lock during the page change.
        var locksTaken: [Bool] = []
        let threadsFinished = DispatchGroup()

        func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> NSView? {
            let objects = lockedObjects
            lockedObjects = []
            for object in objects {
                nonisolated(unsafe) let lockedObject = object
                let lockTaken = DispatchSemaphore(value: 0)
                threadsFinished.enter()
                Thread.detachNewThread { [threadsFinished] in
                    objc_sync_enter(lockedObject)
                    lockTaken.signal()
                    objc_sync_exit(lockedObject)
                    threadsFinished.leave()
                }
                locksTaken.append(lockTaken.wait(timeout: .now() + 0.3) == .success)
            }
            return nil
        }
    }

    private func makeView(showing document: PDFDocument, overlayProvider: LockProbe? = nil) -> PDFView {
        let view = PDFView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))
        view.autoScales = false
        view.scaleFactor = 0.5
        view.pageOverlayViewProvider = overlayProvider
        view.document = document
        view.layoutDocumentView()
        return view
    }

    private func makeDocument(pageCount: Int) -> PDFDocument {
        let document = PDFDocument()
        for pageIndex in 0..<pageCount { document.insert(PDFPage(), at: pageIndex) }
        return document
    }

    func testTheGuardIsAroundThisPDFKitsPageChanges() throws {
        _ = PDFView() // PDFKit registers its private classes once a public one is used.
        XCTAssertTrue(PDFPageChangeGuard.install(), "PDFKit's document view no longer has the fields and methods the guard uses.")
    }

    func testAPageChangeHoldsTheLocksOfPDFKitsQueue() throws {
        PDFPageChangeGuard.install()
        let document = makeDocument(pageCount: 6)
        let probe = LockProbe()
        let view = makeView(showing: document, overlayProvider: probe)
        let documentView = try XCTUnwrap(view.documentView)
        let fields = try XCTUnwrap(PDFPageChangeGuard.lockedFields(of: type(of: documentView)))
        let lockedObjects = PDFPageChangeGuard.lockedObjects(of: documentView, in: fields)
        XCTAssertEqual(lockedObjects.map { object in String(describing: type(of: object)) }.first, "PDFPageBackgroundManager",
                       "PDFKit's queue takes this lock first.")
        XCTAssertEqual(lockedObjects.count, 2)

        probe.lockedObjects = lockedObjects
        document.insert(PDFPage(), at: 1)

        XCTAssertEqual(probe.locksTaken, [false, false], "No other thread gets either lock while a page is added.")
        XCTAssertEqual(probe.threadsFinished.wait(timeout: .now() + 5), .success, "Both locks are let go of afterwards.")
        withExtendedLifetime(view) {}
    }

    func testPagesAreLaidOutAfterPageChanges() throws {
        PDFPageChangeGuard.install()
        let document = makeDocument(pageCount: 6)
        let view = makeView(showing: document)
        let documentView = try XCTUnwrap(view.documentView)
        let heightOfSixPages = documentView.frame.height

        document.insert(PDFPage(), at: 1)
        XCTAssertGreaterThan(documentView.frame.height, heightOfSixPages)
        document.removePage(at: 0)
        XCTAssertEqual(documentView.frame.height, heightOfSixPages, accuracy: 0.5)
    }
}
#endif
