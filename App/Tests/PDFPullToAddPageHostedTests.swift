/**
 * File: PDFPullToAddPageHostedTests.swift
 * ---------------------------------------
 * Layer: Tests
 * Description: Two fingers or one pulling a PDF's pages up past the last one add a page while writing, and to a notebook
 *              being read; a short pull and a pull past slides being read add none; the zoom saved for writing comes back.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 26/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
@testable import GraphiteUI

@MainActor
final class PDFPullToAddPageHostedTests: XCTestCase {
    private var temporaryLocations: [URL] = []

    override func tearDown() async throws {
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        temporaryLocations = []
    }

    private func showNotebook(pageCount: Int, isWriting: Bool) async throws -> (session: PDFSession, view: GraphitePDFDisplayView, window: UIWindow) {
        try await show(try makeHostedBlankNotebook(named: "PullToAddPage", pageCount: pageCount), isWriting: isWriting)
    }

    private func show(_ location: URL, isWriting: Bool) async throws -> (session: PDFSession, view: GraphitePDFDisplayView, window: UIWindow) {
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        session.isWriting = isWriting
        let controller = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("the PDF shows") { (session.pdfView as? GraphitePDFDisplayView)?.window === window }
        let view = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        try await waitUntil("the pages are laid out") { (view.pagesScrollView?.contentSize.height ?? 0) > 0 && view.pendingInitialPage == nil }
        if isWriting { try await waitForPalette(over: view) }
        return (session, view, window)
    }

    /// A phone's palette docks over the bottom of the pages a moment after writing starts, and moves their end.
    private func waitForPalette(over view: GraphitePDFDisplayView) async throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        try await waitUntil("the pages have room for the palette") { (view.pagesScrollView?.contentInset.bottom ?? 0) > 40 }
    }

    private func scrollToEnd(of view: GraphitePDFDisplayView) async throws {
        let scrollView = try XCTUnwrap(view.pagesScrollView)
        func end() -> CGFloat {
            max(-scrollView.adjustedContentInset.top, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        }
        // The iPhone's bars take another height as the pages scroll, which moves the end.
        for round in 0..<6 {
            if round > 0, abs(scrollView.contentOffset.y - end()) < 0.5 { break }
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: end()), animated: false)
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 400)
        }
        XCTAssertEqual(scrollView.contentOffset.y, end(), accuracy: 0.5, "The pages are at their end.")
    }

    /// Pulls the pages up by `distance` with two fingers, which scroll whether or not a finger draws, or with one, and looks
    /// midway.
    /// - Parameter spread: How much further apart two fingers end than they began.
    private func pull(_ view: GraphitePDFDisplayView, in window: UIWindow, by distance: CGFloat, fingerCount: Int = 2, spread: CGFloat = 0,
                      beforeRelease: () -> Void = {}) async {
        let middle = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY + 100), to: window)
        let starts = fingerCount == 1 ? [middle] : [CGPoint(x: middle.x - 60, y: middle.y), CGPoint(x: middle.x + 60, y: middle.y)]
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: starts)
        await touches.slide(to: starts.map { start in
            CGPoint(x: start.x + (start.x < middle.x ? -spread : start.x > middle.x ? spread : 0) / 2, y: start.y - distance)
        }, steps: 30)
        await touches.hold(seconds: 0.2)
        beforeRelease()
        touches.end()
    }

    private func attachPicture(of window: UIWindow, named name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAPullPastTheLastPageAddsAPageAndAShortOneDoesNot() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let (session, view, window) = try await showNotebook(pageCount: 2, isWriting: true)
        try await scrollToEnd(of: view)

        await pull(view, in: window, by: 60) {
            XCTAssertEqual(self.hint(in: view)?.title, "Pull to Add a Page")
            self.attachPicture(of: window, named: "Pull to Add a Page")
        }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        XCTAssertEqual(session.pageCount, 2, "A short pull springs back.")
        XCTAssertNil(hint(in: view))

        try await scrollToEnd(of: view)
        await pull(view, in: window, by: 420) {
            XCTAssertEqual(self.hint(in: view)?.title, "Release to Add a Page")
            self.attachPicture(of: window, named: "Release to Add a Page")
        }
        try await waitUntil("the page is added") { session.pageCount == 3 }
        try await waitUntil("the new page shows") { session.currentPageIndex == 2 }
        XCTAssertNil(hint(in: view))
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 800)
        attachPicture(of: window, named: "The page added")
        XCTAssertEqual(session.pageCount, 3, "One pull adds one page.")
        let newPage = try XCTUnwrap(session.document.page(at: 2))
        let shownRect = view.convert(newPage.bounds(for: .cropBox), from: newPage)
        XCTAssertTrue(shownRect.intersects(view.bounds.insetBy(dx: 0, dy: view.bounds.height / 4)), "The new page is in the middle of the view: \(shownRect).")
        session.undoManager.undo()
        XCTAssertEqual(session.pageCount, 2, "Undo takes the page away.")
    }

    /// The pull of a hand, some 170 points with one finger, did nothing while 200 were needed (issue #403).
    func testAShortPullOfOneFingerFromTheEndAddsAPage() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let restoreFingers = HostedDevicePreferences.set(false, forKey: PDFAnnotationPreferenceKey.drawsWithFinger)
        defer { restoreFingers() }
        let (session, view, window) = try await showNotebook(pageCount: 2, isWriting: true)
        try await scrollToEnd(of: view)
        await pull(view, in: window, by: 170, fingerCount: 1) { XCTAssertEqual(self.hint(in: view)?.title, "Release to Add a Page") }
        try await waitUntil("the page is added") { session.pageCount == 3 }
    }

    /// Fingers never move quite in step: the least change between them was a pinch, which took the pull (issue #403).
    func testTwoFingersThatDrawApartALittleStillAddAPage() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let (session, view, window) = try await showNotebook(pageCount: 2, isWriting: true)
        for (pullIndex, spread) in ([12, -12, 20] as [CGFloat]).enumerated() {
            view.autoScales = true
            try await scrollToEnd(of: view)
            await pull(view, in: window, by: 260, spread: spread) { XCTAssertEqual(self.hint(in: view)?.title, "Release to Add a Page", "Apart by \(spread).") }
            try await waitUntil("page \(pullIndex + 3) is added") { session.pageCount == pullIndex + 3 }
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 700)
        }
        // Fingers that zoom at the end of the pages add none.
        try await scrollToEnd(of: view)
        await pull(view, in: window, by: 0, spread: -70)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 700)
        XCTAssertEqual(session.pageCount, 5)
    }

    /// At the end of a notebook, writing starts and a page is pulled up: the palette a phone docks there took the pull.
    func testAShortPullAddsAPageAfterWritingStartsAtTheEnd() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let restoreFingers = HostedDevicePreferences.set(false, forKey: PDFAnnotationPreferenceKey.drawsWithFinger)
        defer { restoreFingers() }
        let (session, view, window) = try await showNotebook(pageCount: 3, isWriting: false)
        try await scrollToEnd(of: view)
        let scrollView = try XCTUnwrap(view.pagesScrollView)
        session.isWriting = true
        try await waitUntil("writing starts") { view.pullToAddPage.isWriting }
        try await waitForPalette(over: view)
        try await waitUntil("the end of the pages shows above the palette") {
            abs(scrollView.contentOffset.y - (scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)) < 1
        }
        await pull(view, in: window, by: 170, fingerCount: 1)
        try await waitUntil("the page is added") { session.pageCount == 4 }
    }

    /// Only pages at their end follow the palette: the place someone reads further up stays.
    func testPagesAwayFromTheirEndStayAsThePaletteComes() async throws {
        let (session, view, _) = try await showNotebook(pageCount: 3, isWriting: false)
        let scrollView = try XCTUnwrap(view.pagesScrollView)
        let place = scrollView.contentOffset.y + 200
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: place), animated: false)
        session.isWriting = true
        try await waitUntil("writing starts") { view.pullToAddPage.isWriting }
        try await waitForPalette(over: view)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        XCTAssertEqual(scrollView.contentOffset.y, place, accuracy: 1)
    }

    func testAPullWhileReadingAddsAPageToANotebook() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let (session, view, window) = try await showNotebook(pageCount: 2, isWriting: false)
        try await scrollToEnd(of: view)
        await pull(view, in: window, by: 170, fingerCount: 1) { XCTAssertEqual(self.hint(in: view)?.title, "Pull to Add a Page") }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        XCTAssertEqual(session.pageCount, 2, "Reading, the pull is a long one.")
        try await scrollToEnd(of: view)
        await pull(view, in: window, by: 420, fingerCount: 1)
        try await waitUntil("the page is added") { session.pageCount == 3 }
        XCTAssertFalse(session.isWriting)
    }

    func testAPullPastSlidesBeingReadAddsNoPage() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let slides = try TemporaryVault.make(prefix: "PullPastSlides", for: self).location(of: "Slides.pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: slides) { context in
            for number in 1...4 {
                context.beginPage()
                ("Slide \(number)" as NSString).draw(at: CGPoint(x: 80, y: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 40)])
            }
        }
        let (session, view, window) = try await show(slides, isWriting: false)
        try await scrollToEnd(of: view)
        await pull(view, in: window, by: 420, fingerCount: 1) { XCTAssertNil(self.hint(in: view)) }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        XCTAssertEqual(session.pageCount, 4)
        session.isWriting = true
        try await waitUntil("writing lets a pull add a page") { view.pullToAddPage.isWriting }
    }

    /// The writing zoom comes back after any other, from the keyboard and, when wanted, as writing starts.
    func testTheZoomSavedForWritingComesBack() async throws {
        let restoreScale = HostedDevicePreferences.set(0.0, forKey: PDFWritingZoom.scaleKey)
        let restoreStart = HostedDevicePreferences.set(false, forKey: PDFWritingZoom.showsWhenWritingStartsKey)
        defer { restoreScale(); restoreStart() }
        let (session, view, _) = try await showNotebook(pageCount: 3, isWriting: false)
        let fitted = view.scaleFactor
        func offersWritingZoom() -> Bool { (view.keyCommands ?? []).contains { command in command.title == "Writing Zoom" } }
        XCTAssertFalse(offersWritingZoom())
        view.perform(keyAction: .writingZoom)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.001, "With none saved the zoom stays.")

        let writingScale = fitted * 1.6
        PDFWritingZoom().save(writingScale)
        XCTAssertTrue(offersWritingZoom())
        view.perform(keyAction: .writingZoom)
        XCTAssertEqual(view.scaleFactor, writingScale, accuracy: 0.001)
        view.perform(keyAction: .fitWidth)
        try await waitUntil("the page fits again") { abs(view.scaleFactor - fitted) < 0.01 }

        session.isWriting = true
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 300)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.01, "Writing leaves the zoom unless asked.")
        session.isWriting = false
        _ = HostedDevicePreferences.set(true, forKey: PDFWritingZoom.showsWhenWritingStartsKey)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 100)
        session.isWriting = true
        try await waitUntil("writing starts at its zoom") { abs(view.scaleFactor - writingScale) < 0.001 }
    }

    private func hint(in view: UIView) -> PDFPullToAddPageHint? {
        view.subviews.lazy.compactMap { subview in subview as? PDFPullToAddPageHint }.first
    }
}
#endif
