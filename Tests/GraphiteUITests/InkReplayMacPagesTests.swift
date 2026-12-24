/**
 * File: InkReplayMacPagesTests.swift
 * ----------------------------------
 * Layer: Tests
 * Description: On the Mac, a replay's writing over the pages: where the page's own ink is, dimmed until written, and the ink given back as it closes; and the player's size.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
import XCTest
import GraphiteApple
import GraphiteCore
import GraphiteTestSupport
@testable import GraphiteUI

@MainActor
final class InkReplayMacPagesTests: XCTestCase {
    private func shownNotebook(rotation: Int = 0) async throws -> (window: NSWindow, view: GraphiteMacPDFView, session: PDFSession) {
        let vault = try TemporaryVault.make(prefix: "InkReplayMacPages", for: self)
        let session = try await PDFSession.open(try await InkReplayTestNotebook.make(in: vault, rotation: rotation).location)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hostingView = NSHostingView(rootView: GraphitePDFView(session: session, input: PDFAnnotationInput(isEnabled: false, drawsWithFinger: false,
                                                                                                             showsToolPicker: false)))
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        try await waitUntil("the PDF view is laid out") { (session.pdfView?.frame.height ?? 0) > 0 }
        let view = try XCTUnwrap(session.pdfView as? GraphiteMacPDFView)
        try await waitUntil("the page's own ink shows") { view.pageInkLayers?.pagesWithPictures.isEmpty == false }
        return (window, view, session)
    }

    private func replay(of session: PDFSession, in view: PDFView, chosen: @escaping @MainActor (Double) -> Void = { _ in }) throws -> InkReplayPages {
        let recording = try XCTUnwrap(PDFInkRecordingReader.recordings(at: session.currentBaseline.location).first)
        return InkReplayPages(view: view, snapshot: session.currentBaseline, recording: recording,
                              actions: InkReplayDisplayActions(strokeWasChosen: chosen, personScrolled: {}))
    }

    private func settledFirstPage(of pages: InkReplayPages) async throws -> InkReplayPageView {
        try await waitUntil("the first page's writing is drawn") { pages.shownPageViews[0]?.isSettled == true }
        return try XCTUnwrap(pages.shownPageViews[0])
    }

    /// How dark the page's picture is over each of the first page's strokes, 0 to 1, and where in the view that is: read from
    /// the layers the view shows.
    private func darkness(of pageView: InkReplayPageView, atPagePoint point: CGPoint) throws -> Double {
        let size = pageView.bounds.size
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: Int(size.width) * 4,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        try XCTUnwrap(pageView.layer).render(in: context)
        // The view point that is this point of the page, found as a click finds the page's.
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var darkest = 0.0
        for column in stride(from: 0, to: Int(size.width), by: 1) {
            for row in stride(from: 0, to: Int(size.height), by: 1) {
                let pagePoint = pageView.pagePoint(at: CGPoint(x: Double(column) + 0.5, y: size.height - Double(row) - 0.5))
                guard abs(pagePoint.x - point.x) < 1.5, abs(pagePoint.y - point.y) < 1.5 else { continue }
                darkest = max(darkest, Double(bytes[row * context.bytesPerRow + column * 4 + 3]) / 255)
            }
        }
        return darkest
    }

    private func checkTheWritingAppears(rotation: Int) async throws {
        let (window, view, session) = try await shownNotebook(rotation: rotation)
        defer { window.close() }
        let pages = try replay(of: session, in: view)
        pages.show(seconds: 6)
        let pageView = try await settledFirstPage(of: pages)
        // Over the page, wherever it is on screen.
        let page = try XCTUnwrap(view.document?.page(at: 0))
        let pageFrame = view.convert(page.bounds(for: .cropBox), from: page), shownFrame = view.convert(pageView.bounds, from: pageView)
        for (shown, expected) in [(shownFrame.minX, pageFrame.minX), (shownFrame.minY, pageFrame.minY), (shownFrame.width, pageFrame.width),
                                  (shownFrame.height, pageFrame.height)] { XCTAssertEqual(shown, expected, accuracy: 1) }

        let written = CGPoint(x: 120, y: 100), untimed = CGPoint(x: 120, y: 200), later = CGPoint(x: 120, y: 300)
        XCTAssertGreaterThan(try darkness(of: pageView, atPagePoint: written), 0.9, "Written at 5 seconds.")
        XCTAssertGreaterThan(try darkness(of: pageView, atPagePoint: untimed), 0.9, "Not from the recording: it shows throughout.")
        let dimmed = try darkness(of: pageView, atPagePoint: later)
        XCTAssertGreaterThan(dimmed, 0.1)
        XCTAssertLessThan(dimmed, 0.5, "Written at 20 seconds, so dimmed at 6.")

        pages.show(seconds: 19)
        XCTAssertTrue(pageView.isSettled, "Nothing is drawn while no stroke comes.")
        XCTAssertEqual(pageView.addedPictureCount, 0)
        pages.show(seconds: 20)
        try await waitUntil("the stroke of 20 seconds is there") { pageView.isSettled }
        XCTAssertEqual(pageView.addedPictureCount, 1, "Only it was drawn.")
        pages.show(seconds: 4)
        try await waitUntil("the time went back") { pageView.isSettled }
        XCTAssertEqual(pageView.addedPictureCount, 0)
        XCTAssertLessThan(try darkness(of: pageView, atPagePoint: written), 0.5)
        pages.stop()
        XCTAssertNil(pageView.superview)
    }

    func testTheWritingIsWhereThePagesInkIsAndAppearsWhenItWasWritten() async throws { try await checkTheWritingAppears(rotation: 0) }

    func testTheWritingOfATurnedPageIsWhereItsInkIs() async throws { try await checkTheWritingAppears(rotation: 90) }

    func testThePagesOwnInkIsHiddenWhileItIsReplayedAndIsThereAgainAfterwards() async throws {
        let (window, view, session) = try await shownNotebook()
        defer { window.close() }
        let page = try XCTUnwrap(view.document?.page(at: 0)), document = try XCTUnwrap(view.document as? PDFShownDocument)
        let editCount = session.changeVersion
        let pages = try replay(of: session, in: view)
        XCTAssertFalse(document.pageInkLayers.isHiddenForReplay(page), "The page keeps its ink until the replay's is drawn.")
        _ = try await settledFirstPage(of: pages)
        XCTAssertTrue(document.pageInkLayers.isHiddenForReplay(page))
        XCTAssertEqual(Self.inkViews(in: view).map(\.alphaValue).min(), 0)
        pages.stop()
        XCTAssertFalse(document.pageInkLayers.isHiddenForReplay(page))
        XCTAssertTrue(Self.inkViews(in: view).allSatisfy { inkView in inkView.alphaValue == 1 })
        XCTAssertEqual(session.changeVersion, editCount, "Nothing of the PDF changed.")
        XCTAssertFalse(session.hasUnsavedChanges)
    }

    func testAPageWithoutWritingFromTheRecordingStaysAsItIsAndPagesFurtherAwayHaveNoPictures() async throws {
        let (window, view, session) = try await shownNotebook()
        defer { window.close() }
        let pages = try replay(of: session, in: view)
        _ = try await settledFirstPage(of: pages)
        XCTAssertNil(pages.shownPageViews[1])
        pages.bringIntoView(pageAt: 2)
        try await waitUntil("the third page's writing is drawn and the first page's gone") {
            pages.shownPageViews[2]?.isSettled == true && pages.shownPageViews[0] == nil
        }
        pages.stop()
    }

    func testAClickOnAStrokeChoosesWhenItWasWrittenAndOneBesideItIsThePages() async throws {
        let (window, view, session) = try await shownNotebook()
        defer { window.close() }
        var chosen: [Double] = []
        let pages = try replay(of: session, in: view) { seconds in chosen.append(seconds) }
        let pageView = try await settledFirstPage(of: pages)
        // The view point of a page's point: this page is not turned.
        let scale = pageView.bounds.width / pageView.ink.pageSize.width
        func viewPoint(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: pageView.bounds.height - point.y * scale) }
        let container = try XCTUnwrap(pageView.superview)
        XCTAssertTrue(pageView.hitTest(container.convert(viewPoint(CGPoint(x: 120, y: 300)), from: pageView)) === pageView)
        XCTAssertNil(pageView.hitTest(container.convert(viewPoint(CGPoint(x: 120, y: 250)), from: pageView)))
        XCTAssertNil(pageView.hitTest(container.convert(viewPoint(CGPoint(x: 120, y: 200)), from: pageView)), "Writing from before has no time.")
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: pageView.convert(viewPoint(CGPoint(x: 120, y: 300)), to: nil), modifierFlags: [],
                                                     timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        pageView.mouseDown(with: click)
        XCTAssertEqual(chosen.count, 1)
        XCTAssertEqual(try XCTUnwrap(chosen.first), 20, accuracy: 0.01)
        pages.stop()
    }

    func testAPageMostlyOutOfViewIsBroughtIntoView() {
        let bounds = CGRect(x: 0, y: 0, width: 600, height: 800)
        XCTAssertTrue(InkReplayPages.isSufficientlyInView(pageFrame: CGRect(x: 0, y: 100, width: 600, height: 780), viewBounds: bounds))
        XCTAssertFalse(InkReplayPages.isSufficientlyInView(pageFrame: CGRect(x: 0, y: 700, width: 600, height: 780), viewBounds: bounds))
        XCTAssertTrue(InkReplayPages.isSufficientlyInView(pageFrame: CGRect(x: 0, y: -1_000, width: 600, height: 3_000), viewBounds: bounds), "Zoomed in.")
        XCTAssertFalse(InkReplayPages.isSufficientlyInView(pageFrame: CGRect(x: 0, y: 900, width: 600, height: 780), viewBounds: bounds))
    }

    func testAPicturesPixelsAreBounded() {
        let pageSize = CGSize(width: 595, height: 842)
        XCTAssertEqual(InkReplayPainter.pixelsPerPoint(shownAt: 2, pageSize: pageSize, maximumPixelCount: InkReplayPainter.maximumPixelCount), 2)
        let zoomedIn = InkReplayPainter.pixelsPerPoint(shownAt: 16, pageSize: pageSize, maximumPixelCount: InkReplayPainter.maximumPixelCount)
        XCTAssertLessThanOrEqual(pageSize.width * pageSize.height * zoomedIn * zoomedIn, InkReplayPainter.maximumPixelCount + 1)
    }

    private static func inkViews(in view: NSView) -> [MacPDFPageInkView] {
        view.subviews.flatMap { subview in ((subview as? MacPDFPageInkView).map { inkView in [inkView] } ?? []) + inkViews(in: subview) }
    }

    // MARK: The player

    func testThePlayerFitsAPhonesWidthInOneRowAndInTwoWithLargeText() async throws {
        let vault = try TemporaryVault.make(prefix: "InkReplayMacPages", for: self)
        let session = try await PDFSession.open(try await InkReplayTestNotebook.make(in: vault).location)
        let model = InkReplayModel(clock: ManualClock(), makeAudio: { _ in SilentReplayAudio(length: 4_000) },
                                   makeDisplay: { _, _, _, actions in NotedReplayDisplay(actions: actions) })
        await model.findRecordings(in: session)
        model.open(try XCTUnwrap(model.recordings.first), in: session, view: PDFView(), vaultRoot: vault.root)
        try await waitUntil("the replay is ready") { model.phase == .ready }
        func size(_ textSize: DynamicTypeSize) -> CGSize {
            let controller = NSHostingController(rootView: InkReplayPlayerBar(replay: model, choose: { _ in }).environment(\.dynamicTypeSize, textSize))
            return controller.sizeThatFits(in: CGSize(width: 375, height: 800))
        }
        let ordinary = size(.large), largest = size(.accessibility3)
        XCTAssertLessThanOrEqual(ordinary.width, 375)
        XCTAssertLessThanOrEqual(ordinary.height, InkReplayPlayerBar.touchSide + 8 + 2 * InkReplayPlayerBar.margin + 1, "One row.")
        XCTAssertGreaterThanOrEqual(ordinary.height, InkReplayPlayerBar.touchSide + 2 * InkReplayPlayerBar.margin)
        XCTAssertLessThanOrEqual(largest.width, 375)
        XCTAssertGreaterThan(largest.height, ordinary.height + 30, "The slider has a row of its own.")
        XCTAssertEqual(InkReplayPlayerBar.formatted(75), "1:15")
        XCTAssertEqual(InkReplayPlayerBar.formatted(4_000), "1:06:40")
        model.close()
    }
}
#endif
