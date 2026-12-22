/**
 * File: TouchComfortHostedTests.swift
 * -----------------------------------
 * Layer: Tests
 * Description: What a finger and a keyboard meet on the iPhone and the iPad: a zoomed picture that keeps its place in a new
 *              size, taps beside it, button sizes over embeds, a PDF's keys, and the Pencil palette's opening.
 *
 * Authors: Bahey Shalash
 * Version: 0.01
 * Date: 21/12/2026
 */

#if os(iOS)
import XCTest
import PDFKit
import SwiftUI
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class TouchComfortHostedTests: XCTestCase {
    private func makeWindow(_ view: UIView, size: CGSize = CGSize(width: 600, height: 800)) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let controller = UIViewController()
        controller.view.addSubview(view)
        view.frame = window.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        addTeardownBlock { @MainActor in window.isHidden = true; window.rootViewController = nil }
        return window
    }

    private func picture(_ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in UIColor.systemTeal.setFill(); context.fill(CGRect(origin: .zero, size: size)) }
    }

    // MARK: The zoomed picture

    func testAZoomedPictureKeepsItsMiddleInANewSize() throws {
        let scrollView = ZoomingImageScrollView()
        scrollView.image = picture(CGSize(width: 2000, height: 1500))
        let window = try makeWindow(scrollView)
        scrollView.zoomScale = scrollView.minimumZoomScale * 3
        scrollView.contentOffset = CGPoint(x: 700, y: 500)
        func middle() -> CGPoint { CGPoint(x: scrollView.bounds.midX / scrollView.zoomScale, y: scrollView.bounds.midY / scrollView.zoomScale) }
        let before = middle()

        window.frame.size = CGSize(width: 800, height: 600)
        scrollView.frame = window.bounds
        scrollView.layoutIfNeeded()

        XCTAssertEqual(middle().x, before.x, accuracy: 2)
        XCTAssertEqual(middle().y, before.y, accuracy: 2)
    }

    func testATapBesideThePictureClosesItAtOnceAndOneOnItAfterAMoment() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let scrollView = ZoomingImageScrollView()
        scrollView.image = picture(CGSize(width: 1200, height: 300))
        var closeTimes: [ContinuousClock.Instant] = []
        scrollView.singleTapWhileFitted = { closeTimes.append(.now) }
        let window = try makeWindow(scrollView)
        func tap(at point: CGPoint) {
            let touches = SynthesizedTouches(window: window)
            touches.begin(at: [point])
            touches.end()
        }
        tap(at: CGPoint(x: 300, y: 60))
        XCTAssertEqual(closeTimes.count, 1, "Nothing is waited for beside the picture.")

        let start = ContinuousClock.now
        tap(at: CGPoint(x: 300, y: 400))
        XCTAssertEqual(closeTimes.count, 1, "On the picture the tap may be the first of two.")
        try await waitUntil("the picture closes") { closeTimes.count == 2 }
        XCTAssertLessThan(try XCTUnwrap(closeTimes.last) - start, .milliseconds(340), "Sooner than the system's double tap gives up.")
    }

    func testTwoQuickTapsZoomIntoThePicture() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let scrollView = ZoomingImageScrollView()
        scrollView.image = picture(CGSize(width: 1200, height: 900))
        var closeCount = 0
        scrollView.singleTapWhileFitted = { closeCount += 1 }
        let window = try makeWindow(scrollView)
        let fitted = scrollView.zoomScale
        for _ in 0..<2 {
            let touches = SynthesizedTouches(window: window)
            touches.begin(at: [CGPoint(x: 300, y: 400)])
            touches.end()
            try await expectThroughout(seconds: 0.06)
        }
        try await waitUntil("the picture is zoomed in") { scrollView.zoomScale > fitted * 1.2 }
        try await expectThroughout(seconds: 0.4, "the picture stays open") { closeCount == 0 }
    }

    // MARK: Buttons over embeds

    func testButtonsOverEmbedsAreAFingertipWide() {
        XCTAssertGreaterThanOrEqual(EmbeddedMediaPlayer.barButtonSide, 44)
        XCTAssertGreaterThanOrEqual(EmbeddedPDFViewer.toolbarButtonSize.width, 44)
        XCTAssertGreaterThanOrEqual(EmbeddedPDFViewer.toolbarButtonSize.height, 44)
    }

    // MARK: A PDF's keys

    private func makePDFView(pageCount: Int) throws -> GraphitePDFDisplayView {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 560)).pdfData { context in
            for page in 0..<pageCount {
                context.beginPage()
                ("Page \(page + 1)" as NSString).draw(at: CGPoint(x: 40, y: 40))
            }
        }
        let view = GraphitePDFDisplayView()
        view.document = try XCTUnwrap(PDFDocument(data: data))
        view.autoScales = true
        return view
    }

    func testThePDFsKeysZoomAndTurnPages() async throws {
        let view = try makePDFView(pageCount: 5)
        _ = try makeWindow(view)
        view.go(to: try XCTUnwrap(view.document?.page(at: 0)))
        let document = try XCTUnwrap(view.document)
        func pageIndex() -> Int? { view.currentPage.map(document.index(for:)) }

        let fitted = view.scaleFactor
        view.perform(keyAction: .zoomIn)
        XCTAssertEqual(view.scaleFactor, fitted * PDFKeyAction.zoomStep, accuracy: 0.01)
        XCTAssertFalse(view.autoScales)
        view.perform(keyAction: .zoomOut)
        XCTAssertEqual(view.scaleFactor, fitted, accuracy: 0.01)
        view.perform(keyAction: .zoomIn)
        view.perform(keyAction: .fitWidth)
        XCTAssertTrue(view.autoScales)

        view.perform(keyAction: .nextPage)
        try await waitUntil("the second page shows") { pageIndex() == 1 }
        view.perform(keyAction: .previousPage)
        try await waitUntil("the first page shows") { pageIndex() == 0 }
        view.perform(keyAction: .lastPage)
        try await waitUntil("the last page shows") { pageIndex() == 4 }
        view.perform(keyAction: .firstPage)
        try await waitUntil("the first page shows again") { pageIndex() == 0 }
    }

    func testTheArrowsBelongToATextFieldWhileItIsTypedIn() throws {
        let view = try makePDFView(pageCount: 2)
        let window = try makeWindow(view)
        func titles() -> Set<String> { Set((view.keyCommands ?? []).map(\.title)) }
        XCTAssertTrue(titles().isSuperset(of: ["Zoom In", "Zoom Out", "Fit Width", "Next Page", "Previous Page", "First Page", "Last Page"]),
                      "\(titles()), with \(String(describing: FileUndoKeyResponder.firstResponder(in: window))) typed in")
        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        view.addSubview(field)
        field.becomeFirstResponder()
        XCTAssertTrue(field.isFirstResponder, "\(window)")
        XCTAssertTrue(titles().contains("Zoom In"))
        XCTAssertFalse(titles().contains("Next Page"))
        field.resignFirstResponder()
    }

    // MARK: The Pencil's palette

    /// The palette spreads from the tip: the tip's own point does not move.
    func testThePaletteOpensFromThePencilsTip() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 700), tip = CGPoint(x: 820, y: 130)
        let transform = PencilArcPaletteOverlay.gathered(towards: tip, in: bounds)
        func drawn(_ point: CGPoint) -> CGPoint {
            let moved = CGPoint(x: point.x - bounds.midX, y: point.y - bounds.midY).applying(transform)
            return CGPoint(x: moved.x + bounds.midX, y: moved.y + bounds.midY)
        }
        XCTAssertEqual(drawn(tip).x, tip.x, accuracy: 0.01)
        XCTAssertEqual(drawn(tip).y, tip.y, accuracy: 0.01)
        XCTAssertEqual(drawn(CGPoint(x: 720, y: 130)).x, 740, accuracy: 0.01, "Everything else starts nearer to the tip.")
    }

    // MARK: Name fields

    func testANameFieldIsFocusedOnlyWithAHardwareKeyboard() async throws {
        for isAttached in [true, false] {
            let field = TextField("Name", text: .constant("")).modifier(OptionalNameFocus(isHardwareKeyboardAttached: { isAttached }))
            let host = UIHostingController(rootView: field)
            let window = try makeWindow(UIView())
            window.rootViewController = host
            window.layoutIfNeeded()
            func hasKeyboard() -> Bool { FileUndoKeyResponder.firstResponder(in: window) is UITextField }
            if isAttached {
                try await waitUntil("the field has the cursor") { hasKeyboard() }
            } else {
                try await expectThroughout(seconds: 0.5, "no keyboard rises over the sheet unasked") { !hasKeyboard() }
            }
            window.endEditing(true)
        }
    }
}
#endif
