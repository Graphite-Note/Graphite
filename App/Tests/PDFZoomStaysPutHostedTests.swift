/**
 * File: PDFZoomStaysPutHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: The zoom saved for writing stays as the window changes width and a PDF is opened, a locked zoom takes no
 *              pinch, a double tap goes between two zooms, also while a copy waits to be pasted, and a pinch shows its
 *              percentage.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 01/01/2027
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteApple
@testable import GraphiteUI

/// Issue #403, comment of 2026-12-25: "Zoom doesnt stay put".
@MainActor
final class PDFZoomStaysPutHostedTests: XCTestCase {
    private var temporaryLocations: [URL] = []
    private var restorePreferences: () -> Void = {}

    override func setUp() async throws {
        // A copy left on the system's pasteboard is offered to these tests' taps.
        try usePrivateLassoPasteboard()
        restorePreferences = HostedDevicePreferences.saving([PDFWritingZoom.scaleKey, PDFWritingZoom.showsWhenWritingStartsKey,
                                                             PDFAnnotationPreferenceKey.locksZoom, PDFAnnotationPreferenceKey.drawsWithFinger])
        _ = HostedDevicePreferences.set(0.0, forKey: PDFWritingZoom.scaleKey)
        _ = HostedDevicePreferences.set(false, forKey: PDFWritingZoom.showsWhenWritingStartsKey)
        _ = HostedDevicePreferences.set(false, forKey: PDFAnnotationPreferenceKey.locksZoom)
        _ = HostedDevicePreferences.set(false, forKey: PDFAnnotationPreferenceKey.drawsWithFinger)
    }

    override func tearDown() async throws {
        restorePreferences()
        for location in temporaryLocations { try? FileManager.default.removeItem(at: location) } // A file left in the temporary folder harms nothing.
        temporaryLocations = []
    }

    private func show(isWriting: Bool) async throws -> (session: PDFSession, view: GraphitePDFDisplayView, window: UIWindow) {
        let location = try makeHostedBlankNotebook(named: "ZoomStaysPut", pageCount: 3)
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        session.isWriting = isWriting
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) })
        window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true; window.rootViewController = nil }
        return (session, try await shownView(of: session, in: window), window)
    }

    private func shownView(of session: PDFSession, in window: UIWindow) async throws -> GraphitePDFDisplayView {
        try await waitUntil("the PDF shows") { (session.pdfView as? GraphitePDFDisplayView)?.window === window }
        let view = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        try await waitUntil("the pages are laid out") { (view.pagesScrollView?.contentSize.height ?? 0) > 0 && view.pendingInitialPage == nil }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        return view
    }

    private func middle(of view: UIView, in window: UIWindow) -> CGPoint {
        view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: window)
    }

    private func pinch(_ view: GraphitePDFDisplayView, in window: UIWindow, beforeRelease: () -> Void = {}) async throws {
        let middle = middle(of: view, in: window)
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [CGPoint(x: middle.x - 60, y: middle.y), CGPoint(x: middle.x + 60, y: middle.y)])
        await touches.slide(to: [CGPoint(x: middle.x - 110, y: middle.y), CGPoint(x: middle.x + 110, y: middle.y)], steps: 25)
        beforeRelease()
        touches.end()
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
    }

    private func doubleTap(at point: CGPoint, in window: UIWindow, touchType: UITouch.TouchType = .direct) async throws {
        for _ in 0..<2 { try await tap(at: point, in: window, touchType: touchType) }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
    }

    private func tap(at point: CGPoint, in window: UIWindow, touchType: UITouch.TouchType = .direct) async throws {
        let touches = SynthesizedTouches(window: window, touchType: touchType)
        touches.begin(at: [point])
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 40)
        touches.end()
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 80)
    }

    private func attachPicture(of window: UIWindow, named name: String) {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTheSavedZoomStaysAsTheWindowChangesWidth() async throws {
        let (_, view, window) = try await show(isWriting: true)
        let fitted = view.scaleFactor, saved = fitted * 1.5
        PDFWritingZoom().save(saved)
        view.showWritingZoom()
        XCTAssertEqual(view.scaleFactor, saved, accuracy: 0.001)
        let width = window.frame.width
        for narrowerWidth in [width * 0.6, width] {
            window.frame.size.width = narrowerWidth
            try await waitUntil("the new width is settled") { !view.isResizing }
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 600)
            XCTAssertEqual(view.scaleFactor, saved, accuracy: 0.002, "At \(narrowerWidth) points.")
        }
        // Any other zoom keeps to the width, as before.
        view.perform(keyAction: .zoomIn)
        let other = view.scaleFactor
        window.frame.size.width = width * 0.6
        try await waitUntil("the zoom follows the width") { !view.isResizing && view.scaleFactor < other * 0.8 }
    }

    func testAPDFOpenedForWritingBeginsAtTheSavedZoomWhenWanted() async throws {
        let (_, firstView, firstWindow) = try await show(isWriting: true)
        let fitted = firstView.scaleFactor, saved = fitted * 1.4
        firstWindow.isHidden = true
        PDFWritingZoom().save(saved)
        let (_, fittedView, fittedWindow) = try await show(isWriting: true)
        XCTAssertEqual(fittedView.scaleFactor, fitted, accuracy: 0.005, "Not asked for, a PDF opens fitted to the width.")
        fittedWindow.isHidden = true

        _ = HostedDevicePreferences.set(true, forKey: PDFWritingZoom.showsWhenWritingStartsKey)
        let (session, view, window) = try await show(isWriting: true)
        XCTAssertEqual(view.scaleFactor, saved, accuracy: 0.001)
        // A view built again comes back to the zoom it had, not to this one.
        view.perform(keyAction: .zoomIn)
        let zoomed = view.scaleFactor
        view.annotationCoordinator?.rebuildViewAfterRecordingInk()
        try await waitUntil("the view is built again") { session.pdfView !== view && session.pdfView != nil }
        let rebuiltView = try await shownView(of: session, in: window)
        XCTAssertEqual(rebuiltView.scaleFactor, zoomed, accuracy: 0.001)
    }

    func testALockedZoomScrollsAndDoesNotPinch() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let (_, view, window) = try await show(isWriting: true)
        let fitted = view.scaleFactor
        _ = HostedDevicePreferences.set(true, forKey: PDFAnnotationPreferenceKey.locksZoom)
        try await waitUntil("the zoom is locked") { view.pagesScrollView?.pinchGestureRecognizer?.allowedTouchTypes.isEmpty == true }
        try await pinch(view, in: window)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.0001)
        view.perform(keyAction: .zoomIn)
        XCTAssertGreaterThan(view.scaleFactor, fitted * 1.05, "The keyboard and the menu still zoom.")
        view.perform(keyAction: .fitWidth)

        _ = HostedDevicePreferences.set(false, forKey: PDFAnnotationPreferenceKey.locksZoom)
        try await waitUntil("the zoom is free") { view.pagesScrollView?.pinchGestureRecognizer?.allowedTouchTypes.isEmpty == false }
        try await pinch(view, in: window)
        XCTAssertGreaterThan(view.scaleFactor, fitted * 1.2)
    }

    func testAPinchShowsItsPercentageAndTheMenuNamesIt() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let (session, view, window) = try await show(isWriting: true)
        XCTAssertNil(view.zoomPercentage.shownTitle)
        try await pinch(view, in: window) {
            XCTAssertEqual(view.zoomPercentage.shownTitle, PDFWritingZoom.title(of: view.scaleFactor))
            self.attachPicture(of: window, named: "The percentage during a pinch")
        }
        try await waitUntil("the percentage goes") { view.zoomPercentage.shownTitle == nil }
        XCTAssertEqual(session.viewerInUse.zoomTitle, PDFWritingZoom.title(of: view.scaleFactor), "Save This Zoom for Writing names the zoom shown.")
        window.frame.size.width *= 0.7
        try await waitUntil("the new width is settled") { !view.isResizing }
        XCTAssertNil(view.zoomPercentage.shownTitle, "A window's width is not a zoom of the person's.")
    }

    func testADoubleTapGoesToTheSavedZoomAndBack() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let (_, view, window) = try await show(isWriting: true)
        let fitted = view.scaleFactor, saved = fitted * 1.5
        PDFWritingZoom().save(saved)
        let tapped = middle(of: view, in: window)
        let page = try XCTUnwrap(view.page(for: view.convert(tapped, from: window), nearest: true))
        let pagePoint = view.convert(view.convert(tapped, from: window), to: page)
        try await doubleTap(at: tapped, in: window)
        XCTAssertEqual(view.scaleFactor, saved, accuracy: 0.001)
        XCTAssertEqual(view.convert(pagePoint, from: page).y, view.convert(tapped, from: window).y, accuracy: 3, "What was tapped stays under the finger.")
        attachPicture(of: window, named: "After a double tap")
        try await doubleTap(at: tapped, in: window)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.005)
        XCTAssertTrue(view.autoScales)

        // Two dots of the Pencil leave the zoom as it is, and so do a finger's that draws.
        try await doubleTap(at: tapped, in: window, touchType: .pencil)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.005)
        _ = HostedDevicePreferences.set(true, forKey: PDFAnnotationPreferenceKey.drawsWithFinger)
        try await waitUntil("a finger draws") { view.pagesScrollView?.panGestureRecognizer.minimumNumberOfTouches == 2 }
        try await doubleTap(at: tapped, in: window)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.005)
    }

    /// Something copied in Graphite is offered to a tap anywhere on a page, which made each double tap PDFKit's own zoom.
    func testADoubleTapGoesToTheSavedZoomWhileACopyWaitsToBePasted() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        LassoPasteboard.copyLiveView("![[Sheet.pdf#page=1&rect=60,300,260,400]]", picture: copiedPicture())
        XCTAssertTrue(LassoPasteboard.holdsCopyMadeHere)
        let (_, view, window) = try await show(isWriting: true)
        let coordinator = try XCTUnwrap(view.annotationCoordinator)
        let fitted = view.scaleFactor, saved = fitted * 1.5
        let tapped = middle(of: view, in: window)
        try await waitUntil("a tap there offers Paste") { coordinator.offersPaste(at: view.convert(tapped, from: window)) }

        // Before a zoom is saved the double tap is PDFKit's.
        try await doubleTap(at: tapped, in: window)
        XCTAssertGreaterThan(view.scaleFactor, fitted * 1.2)
        XCTAssertEqual(coordinator.pasteOffers.offerCount, 0, "The first tap of PDFKit's double tap opens no menu.")
        view.fitWidth()

        PDFWritingZoom().save(saved)
        try await doubleTap(at: tapped, in: window)
        XCTAssertEqual(view.scaleFactor, saved, accuracy: 0.001)
        try await doubleTap(at: tapped, in: window)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.005)
        XCTAssertEqual(coordinator.pasteOffers.offerCount, 0, "The first of two taps opens no menu.")
        attachPicture(of: window, named: "After double taps with a copy waiting")

        // A stroke begun right after a tap is not met by the menu.
        try await tap(at: tapped, in: window)
        XCTAssertNotNil(coordinator.waitingPasteOffer.timer)
        coordinator.canvasViewDidBeginUsingTool(try XCTUnwrap(coordinator.shownCanvas(at: view.convert(tapped, from: window), in: view)))
        XCTAssertNil(coordinator.waitingPasteOffer.timer)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
        XCTAssertEqual(coordinator.pasteOffers.offerCount, 0, "The stroke took the offer back.")

        try await tap(at: tapped, in: window)
        try await waitUntil("a single tap offers Paste") { coordinator.pasteOffers.offerCount == 1 }
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.005)
        coordinator.editMenuInteraction?.dismissMenu()
    }

    private func copiedPicture() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100)).image { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        }
    }

    /// PDFKit zooms at a double tap by itself, which a locked zoom does not.
    func testADoubleTapWithoutASavedZoomIsPDFKitsUntilTheZoomIsLocked() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let (_, view, window) = try await show(isWriting: true)
        let fitted = view.scaleFactor
        let tapped = middle(of: view, in: window)
        try await doubleTap(at: tapped, in: window)
        XCTAssertGreaterThan(view.scaleFactor, fitted * 1.2)
        view.fitWidth()
        _ = HostedDevicePreferences.set(true, forKey: PDFAnnotationPreferenceKey.locksZoom)
        try await waitUntil("the zoom is locked") { view.pagesScrollView?.pinchGestureRecognizer?.allowedTouchTypes.isEmpty == true }
        try await doubleTap(at: tapped, in: window)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.005)
    }

    /// A PDF embedded in a note is written on too, and leaves the zoom saved for writing alone.
    func testTwoDotsOfThePencilLeaveTheZoomOfAnEmbeddedPDF() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        guard SynthesizedTouches.unavailableReason == nil else { return }
        let location = try makeHostedBlankNotebook(named: "ZoomOfAnEmbed", pageCount: 3)
        temporaryLocations.append(location)
        let session = try await PDFSession.open(location)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        let input = PDFAnnotationInput(isEnabled: true, drawsWithFinger: false, showsToolPicker: false)
        window.rootViewController = UIHostingController(rootView: GraphitePDFView(session: session, input: input, isEmbedded: true))
        window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true; window.rootViewController = nil }
        let view = try await shownView(of: session, in: window)
        let fitted = view.scaleFactor
        PDFWritingZoom().save(fitted * 1.3)
        try await doubleTap(at: middle(of: view, in: window), in: window, touchType: .pencil)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.005)
        try await doubleTap(at: middle(of: view, in: window), in: window)
        XCTAssertNotEqual(view.scaleFactor, fitted * 1.3, accuracy: 0.005, "A finger's double tap stays PDFKit's.")
    }

    func testWhatADoubleTapDoes() {
        func action(drawsDots: Bool = false, isTaken: Bool = false, locksZoom: Bool = false, hasWritingZoom: Bool = false) -> PDFDoubleTapAction {
            .of(drawsDots: drawsDots, isTaken: isTaken, locksZoom: locksZoom, hasWritingZoom: hasWritingZoom)
        }
        XCTAssertEqual(action(), .leaveToPDFKit)
        XCTAssertEqual(action(hasWritingZoom: true), .goBetweenZooms)
        XCTAssertEqual(action(locksZoom: true, hasWritingZoom: true), .goBetweenZooms, "It goes to a zoom the person knows.")
        XCTAssertEqual(action(locksZoom: true), .keepZoom)
        XCTAssertEqual(action(isTaken: true, hasWritingZoom: true), .leaveToPDFKit)
        XCTAssertEqual(action(isTaken: true, locksZoom: true), .keepZoom)
        XCTAssertEqual(action(drawsDots: true, hasWritingZoom: true), .keepZoom)
        func asked() -> Bool { XCTFail("Each Pencil stroke begins with this question: the page's objects are not read for it."); return true }
        XCTAssertEqual(PDFDoubleTapAction.of(drawsDots: true, isTaken: asked(), locksZoom: false, hasWritingZoom: true), .keepZoom)
    }
}
#endif
