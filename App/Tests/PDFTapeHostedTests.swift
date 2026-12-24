/**
 * File: PDFTapeHostedTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Hosted iPad tests of tape: the Tape tool's drag lays a strip as one step and draws no ink, a finger's tap while reading
 *              uncovers it and covers it again without changing the PDF, its menu does so while writing, and VoiceOver finds it.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class PDFTapeHostedTests: XCTestCase {
    private var directory: URL!
    private let strip = PDFShape.tape(from: CGPoint(x: 80, y: 430), to: CGPoint(x: 240, y: 430), color: PDFTextColor(red: 0, green: 0, blue: 1))

    override func setUp() async throws {
        directory = try TemporaryVault.make(prefix: "PDFTape", for: self).root
    }

    /// A PDF of one blank page, with the strip where asked, in a window as a pane shows it.
    private func show(withTape: Bool, isWriting: Bool) async throws -> (session: PDFSession, pdfView: GraphitePDFDisplayView, page: PDFPage) {
        let location = directory.appendingPathComponent("Flashcards.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 600)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        if withTape {
            let writing = try await PDFSession.open(location)
            try writing.addShape(strip, on: try XCTUnwrap(writing.document.page(at: 0)))
            try await writing.save()
        }
        let session = try await PDFSession.open(location)
        let input = PDFAnnotationInput(isEnabled: isWriting, drawsWithFinger: true, showsToolPicker: false)
        let hosting = UIHostingController(rootView: GraphitePDFView(session: session, input: input))
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.frame = CGRect(x: 0, y: 0, width: 800, height: 1_000)
        window.rootViewController = hosting
        window.makeKeyAndVisible()
        addTeardownBlock { window.isHidden = true; window.rootViewController = nil }
        try await waitUntil("the PDF shows") { (session.pdfView as? GraphitePDFDisplayView)?.window === window }
        let pdfView = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        try await waitUntil("tape is ready") { pdfView.annotationCoordinator?.tapeInteraction != nil }
        return (session, pdfView, try XCTUnwrap(session.document.page(at: 0)))
    }

    private func windowPoint(_ pagePoint: CGPoint, on page: PDFPage, in pdfView: PDFView) -> CGPoint {
        pdfView.convert(pdfView.convert(pagePoint, from: page), to: nil)
    }

    private func attach(_ window: UIWindow, named name: String) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func descendants<View: UIView>(of view: UIView, as type: View.Type) -> [View] {
        view.subviews.flatMap { subview in (subview as? View).map { found in [found] } ?? descendants(of: subview, as: type) }
    }

    func testTheTapeToolsDragLaysAStripAsOneStepAndDrawsNoInk() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (session, pdfView, page) = try await show(withTape: false, isWriting: true)
        let window = try XCTUnwrap(pdfView.window)
        try await waitUntil("the page's canvas shows") { !self.descendants(of: pdfView, as: HistoryCanvasView.self).isEmpty }
        let canvas = try XCTUnwrap(descendants(of: pdfView, as: HistoryCanvasView.self).first)
        // Chosen as the palette's Graphite button does.
        let paletteSelection = PaletteInkSelection.of(window.windowScene)
        paletteSelection.laysTape = true
        defer { paletteSelection.laysTape = false }
        canvas.laysTape = true
        XCTAssertFalse(canvas.isDrawingEnabled)

        let start = windowPoint(CGPoint(x: 100, y: 400), on: page, in: pdfView), end = windowPoint(CGPoint(x: 260, y: 400), on: page, in: pdfView)
        await SynthesizedTouches(window: window).move(paths: [(start, end)], steps: 12, stepSeconds: 0.02, holdSeconds: 0.05)
        try await waitUntil("a strip is laid") { session.tapeAnnotations(on: page).count == 1 }
        attach(window, named: "The strip laid")
        let laid = try XCTUnwrap(session.tapeAnnotations(on: page).first.flatMap(PDFShape.init(annotation:)))
        XCTAssertEqual(laid.boxRectangle.width, 160, accuracy: 12)
        XCTAssertEqual(laid.boxRectangle.height, PDFShape.thinnestTape, accuracy: 4)
        XCTAssertEqual(session.undoManager.undoActionName, "Add Tape")
        XCTAssertEqual(page.annotations.filter { annotation in annotation.type == "Ink" }, [])
        XCTAssertTrue(canvas.laysTape, "The tool stays for the next strip.")

        let onStrip = windowPoint(CGPoint(x: 180, y: 400), on: page, in: pdfView)
        await SynthesizedTouches(window: window).move(paths: [(onStrip, onStrip)], steps: 1, stepSeconds: 0.03, holdSeconds: 0.03)
        try await waitUntil("a tap of the tool uncovers it") { session.tapeAnnotations(on: page).first?.isUncoveredTape == true }
        XCTAssertEqual(session.tapeAnnotations(on: page).count, 1)
        try await SynthesizedStrokes.waitForPageToDraw()
        XCTAssertNil(pdfView.annotationCoordinator?.shapeSelection?.selectedShapeName, "The tap is the tool's alone: no frame takes the next touches.")
        XCTAssertTrue(session.tapeAnnotations(on: page).first?.isUncoveredTape == true, "It was changed once.")
        session.undoManager.undo()
        XCTAssertEqual(session.tapeAnnotations(on: page), [])
    }

    func testAFingersTapWhileReadingUncoversTapeAndCoversItAgain() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (session, pdfView, page) = try await show(withTape: true, isWriting: false)
        let window = try XCTUnwrap(pdfView.window)
        let version = session.changeVersion
        attach(window, named: "The strip covering")
        let onStrip = windowPoint(CGPoint(x: 160, y: 430), on: page, in: pdfView)
        for isUncovered in [true, false] {
            await SynthesizedTouches(window: window).move(paths: [(onStrip, onStrip)], steps: 1, stepSeconds: 0.03, holdSeconds: 0.03)
            try await waitUntil("the tap changes the strip to uncovered: \(isUncovered)") {
                session.tapeAnnotations(on: page).first?.isUncoveredTape == isUncovered
            }
            attach(window, named: isUncovered ? "The strip uncovered" : "The strip covering again")
            // Two taps in quick succession would be PDFKit's double tap, which zooms.
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 600)
        }
        XCTAssertEqual(session.changeVersion, version)
        XCTAssertFalse(session.hasUnsavedChanges)
        XCTAssertFalse(session.undoManager.canUndo)
    }

    func testTheMenuOfSelectedTapeUncoversRecoloursAndDeletesIt() async throws {
        let (session, pdfView, page) = try await show(withTape: true, isWriting: true)
        let controller = try XCTUnwrap(pdfView.annotationCoordinator?.shapeSelection)
        controller.preferences = try IsolatedDeviceState.make(prefix: "PDFTape", for: self).preferences
        let middle = pdfView.convert(CGPoint(x: 160, y: 430), from: page)
        XCTAssertTrue(controller.selectShape(at: middle))
        XCTAssertEqual(controller.frameView?.accessibilityLabel, "Selected tape")
        let titles = try XCTUnwrap(controller.menu()).children.map(\.title)
        XCTAssertEqual(titles, ["Uncover Tape", "Color", "Delete Tape"])
        controller.toggleSelectedTape()
        XCTAssertEqual(controller.menu()?.children.first?.title, "Cover Tape")
        XCTAssertFalse(session.hasUnsavedChanges)

        var style = PDFMarkupShapeStyle(shape: strip)
        style.tapeColor = PDFTextColor(red: 1, green: 1, blue: 1)
        controller.applyStyle(style)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 50)
        XCTAssertEqual(session.undoManager.undoActionName, "Format Tape")
        XCTAssertEqual(PDFTapeColorChoice.stored(in: controller.preferences), style.tapeColor, "The next strip has it too.")
        controller.deleteSelectedShape()
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 50)
        XCTAssertEqual(session.undoManager.undoActionName, "Delete Tape")
        XCTAssertEqual(session.tapeAnnotations(on: page), [])
    }

    func testAFingersTapOnTapeOverAHighlightWhileWritingSelectsTheTape() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (session, pdfView, page) = try await show(withTape: true, isWriting: true)
        page.addAnnotation(PDFAnnotation(bounds: strip.boxRectangle, forType: .highlight, withProperties: nil))
        XCTAssertNotNil(page.markupAnnotation(at: CGPoint(x: 160, y: 430)))
        let onStrip = windowPoint(CGPoint(x: 160, y: 430), on: page, in: pdfView)
        await SynthesizedTouches(window: try XCTUnwrap(pdfView.window)).move(paths: [(onStrip, onStrip)], steps: 1, stepSeconds: 0.03, holdSeconds: 0.03)
        try await waitUntil("the strip is selected, not the mark it hides") {
            pdfView.annotationCoordinator?.shapeSelection?.selectedShapeName == self.strip.name
        }
        XCTAssertFalse(session.tapeAnnotations(on: page).first?.isUncoveredTape == true)
    }

    func testVoiceOverFindsAStripUnderTheInkToo() async throws {
        let (session, pdfView, page) = try await show(withTape: true, isWriting: false)
        let stroke = PortableInkStroke(name: "ink-1", segments: [[CGPoint(x: 80, y: 430), CGPoint(x: 240, y: 430)]], width: 3, red: 0, green: 0, blue: 0,
                                       alpha: 1, outline: nil)
        try session.apply(.updateInk(PDFInkUpdate(pageIndex: 0, group: PDFInkGroups.defaultGroup, removal: .strokes([]), addedStrokes: [stroke],
                                                  editableRecord: nil)))
        try session.arrangeInk(on: page, .bringToFront)
        XCTAssertEqual(page.annotations.compactMap(\.type), ["Square", "Ink"])
        try await waitUntil("the strip is an element") {
            self.descendants(of: pdfView, as: PDFPageObjectsOverInkView.self).contains { view in !view.tapeElements.elements.isEmpty }
        }
    }

    func testVoiceOverFindsAStripAndActivatingItUncoversIt() async throws {
        let (session, pdfView, page) = try await show(withTape: true, isWriting: false)
        func tapeElements() -> [PDFTapeAccessibilityElement] {
            descendants(of: pdfView, as: PDFPageObjectsOverInkView.self).flatMap { view in view.accessibilityElements ?? [] }
                .compactMap { element in element as? PDFTapeAccessibilityElement }
        }
        try await waitUntil("the strip is an element") { tapeElements().count == 1 }
        let element = try XCTUnwrap(tapeElements().first)
        XCTAssertEqual(element.accessibilityLabel, "Tape")
        XCTAssertEqual(element.accessibilityValue, "Covering")
        XCTAssertGreaterThan(element.accessibilityFrameInContainerSpace.width, 0)
        XCTAssertTrue(element.accessibilityActivate())
        XCTAssertEqual(element.accessibilityValue, "Uncovered")
        XCTAssertTrue(session.tapeAnnotations(on: page).first?.isUncoveredTape == true)
        XCTAssertFalse(session.hasUnsavedChanges)
    }
}
#endif
