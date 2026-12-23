/**
 * File: PDFChangedOnAnotherDeviceHostedTests.swift
 * ------------------------------------------------
 * Layer: Tests
 * Description: Hosted test of a PDF written on another device while the iPad shows it: the page written on is taken from
 *              the other device's version, and the page shown beside it keeps its view, its canvas and its ink, undrawn,
 *              at the zoom it was at. A stroke under way on the page written on is kept, beside the other device's.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 23/12/2026
 */

#if os(iOS)
import XCTest
import SwiftUI
import PencilKit
import PDFKit
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// Reported 2026-12-16 with one PDF open on the iPad and on the Mac: each save of the device written on made the other
/// read the whole PDF again, so ink on a page nobody touched blinked, and a page zoomed out past its width zoomed back in.
/// Nothing here plays sound.
@MainActor
final class PDFChangedOnAnotherDeviceHostedTests: XCTestCase {
    private var scene: UIWindowScene {
        get throws { try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first) }
    }

    /// One pen stroke on `pageIndex`, written as the iPad writes ink: annotations and the record its canvas reads.
    private func ink(onPage pageIndex: Int, of session: PDFSession) throws -> PDFEdit {
        let page = try XCTUnwrap(session.document.page(at: pageIndex))
        let cropBox = page.bounds(for: .cropBox)
        let coordinates = try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size)
        var tracker = PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page))
        return .updateInk(tracker.update(for: PKDrawing(strokes: [stroke(atHeight: 200)]), pageIndex: pageIndex, coordinates: coordinates))
    }

    private func stroke(atHeight height: CGFloat) -> PKStroke {
        let points = (0..<12).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: 60 + CGFloat(pointIndex) * 10, y: height), timeOffset: Double(pointIndex) / 120,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
    }

    private func host(_ workspace: WorkspaceModel) throws -> UIWindow {
        let controller = UIHostingController(rootView: GraphiteRootView(workspace: workspace))
        controller.traitOverrides.horizontalSizeClass = .regular
        let window = UIWindow(windowScene: try scene)
        window.frame = CGRect(origin: .zero, size: CGSize(width: 1194, height: 834))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        return window
    }

    func testInkFromAnotherDeviceLeavesThePageBesideItAsItIs() async throws {
        let directory = try TemporaryVault.make(prefix: "PDFChangedOnAnotherDevice", for: self).root
        let otherDevice = try TemporaryVault.make(prefix: "PDFChangedOnAnotherDeviceOther", for: self).root
        let location = directory.appendingPathComponent("Lecture.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 4).write(to: location)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        await workspace.open(try VaultPath("Lecture.pdf"))
        let session = try XCTUnwrap(workspace.pdfSession)
        session.isWriting = true
        try session.apply(ink(onPage: 0, of: session))
        try await session.save()
        let window = try host(workspace)
        defer { window.isHidden = true; window.rootViewController = nil }

        let viewer = workspace.activeDocument.pdfViewer
        try await waitUntil("the PDF shows") { (viewer.view as? GraphitePDFDisplayView)?.window === window }
        let pdfView = try XCTUnwrap(viewer.view as? GraphitePDFDisplayView)
        let coordinator = try XCTUnwrap(pdfView.annotationCoordinator)
        try await waitUntil("the PDF is written on") { coordinator.isWriting }
        // Zoomed out as far as the view lets, which no longer fits the page's width.
        pdfView.autoScales = false
        pdfView.scaleFactor = pdfView.minScaleFactor
        let zoomedOutScale = pdfView.scaleFactor
        let firstPage = try XCTUnwrap(session.document.page(at: 0))
        let secondPage = try XCTUnwrap(session.document.page(at: 1))
        try await waitUntil("the first page's canvas shows its stroke") {
            guard let canvas = coordinator.canvasesByPage[ObjectIdentifier(firstPage)] else { return false }
            return canvas.window === window && !canvas.isRestoringStoredInk && !canvas.keepsInkAnnotationsUntilDrawn && canvas.drawing.strokes.count == 1
        }
        try await waitUntil("the second page has its canvas") { coordinator.canvasesByPage[ObjectIdentifier(secondPage)]?.window === window }
        let firstCanvas = try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(firstPage)])
        let firstDrawing = firstCanvas.drawing
        let decodesBefore = coordinator.storedInkDecodeCount

        // The other device writes on the second page; its save reaches this vault.
        let copy = otherDevice.appendingPathComponent("Lecture.pdf")
        try FileManager.default.copyItem(at: location, to: copy)
        let otherSession = try await PDFSession.open(copy)
        try otherSession.apply(ink(onPage: 1, of: otherSession))
        try await otherSession.save()
        _ = try FileManager.default.replaceItemAt(location, withItemAt: copy)
        await workspace.checkOpenDocumentsForExternalChanges()

        XCTAssertTrue(workspace.pdfSession === session, "The open PDF takes the page; it is not read again whole.")
        XCTAssertTrue(viewer.view === pdfView, "The view stays.")
        XCTAssertTrue(session.document.page(at: 0) === firstPage)
        let takenPage = try XCTUnwrap(session.document.page(at: 1))
        XCTAssertFalse(takenPage === secondPage)
        try await waitUntil("the page taken shows the other device's stroke in its canvas") {
            guard let canvas = coordinator.canvasesByPage[ObjectIdentifier(takenPage)] else { return false }
            return canvas.window === window && !canvas.isRestoringStoredInk && !canvas.keepsInkAnnotationsUntilDrawn && canvas.drawing.strokes.count == 1
        }
        XCTAssertTrue(coordinator.canvasesByPage[ObjectIdentifier(firstPage)] === firstCanvas, "The first page keeps its canvas.")
        XCTAssertEqual(firstCanvas.drawing, firstDrawing, "Its ink is not given again, so PencilKit does not draw it again.")
        XCTAssertEqual(coordinator.storedInkDecodeCount, decodesBefore + 1, "Only the page taken reads its ink.")
        XCTAssertTrue(firstPage.annotations.allSatisfy { annotation in !annotation.shouldDisplay || annotation.value(forAnnotationKey: PDFPageManager.groupKey) == nil },
                      "The first page's ink annotations stay hidden under its canvas.")
        XCTAssertEqual(pdfView.scaleFactor, zoomedOutScale, accuracy: 0.001, "The zoom stays.")
        XCTAssertFalse(pdfView.autoScales)
    }

    // MARK: Ink in hand when the page arrives

    private struct PageWrittenOn {
        let workspace: WorkspaceModel
        let session: PDFSession
        let window: UIWindow
        let coordinator: PDFAnnotationCoordinator
        let page: PDFPage
        let canvas: PDFPageCanvasView
        let location: URL
        let otherDevice: URL
    }

    /// A PDF open for writing, whose first page's canvas takes a pen.
    private func openedForWriting() async throws -> PageWrittenOn {
        let directory = try TemporaryVault.make(prefix: "PDFChangedUnderAStroke", for: self).root
        let otherDevice = try TemporaryVault.make(prefix: "PDFChangedUnderAStrokeOther", for: self).root
        let location = directory.appendingPathComponent("Lecture.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 2).write(to: location)
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        await workspace.open(try VaultPath("Lecture.pdf"))
        let session = try XCTUnwrap(workspace.pdfSession)
        session.isWriting = true
        let window = try host(workspace)
        let viewer = workspace.activeDocument.pdfViewer
        try await waitUntil("the PDF shows") { (viewer.view as? GraphitePDFDisplayView)?.window === window }
        let pdfView = try XCTUnwrap(viewer.view as? GraphitePDFDisplayView)
        let coordinator = try XCTUnwrap(pdfView.annotationCoordinator)
        let page = try XCTUnwrap(session.document.page(at: 0))
        try await waitUntil("the first page's canvas is written on") {
            guard let canvas = coordinator.canvasesByPage[ObjectIdentifier(page)] else { return false }
            return coordinator.isWriting && canvas.window === window && !canvas.isRestoringStoredInk && canvas.delegate === coordinator && canvas.bounds.width > 0
        }
        let canvas = try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(page)])
        try await SynthesizedStrokes.waitForCanvasToDrawAtTheZoom(of: canvas, in: pdfView)
        var preset = InkPreset(ink: .monoline)
        preset.width = 2
        canvas.takeTool(from: PKToolPicker(), fixedTool: PencilToolSelection(kind: .ink, preset: preset, erasesWholeStrokes: true, eraserWidth: 6, isRulerActive: false))
        return PageWrittenOn(workspace: workspace, session: session, window: window, coordinator: coordinator, page: page, canvas: canvas,
                             location: location, otherDevice: otherDevice)
    }

    /// A stroke at height 200 after the first page's ink, in the same group, as the other device's canvas writes it.
    private func inkAfterWhatIsThere(of session: PDFSession) throws -> PDFEdit {
        let page = try XCTUnwrap(session.document.page(at: 0))
        var (tracker, drawing) = try PDFSession.editableInk(on: page)
        drawing.strokes.append(stroke(atHeight: 200))
        let cropBox = page.bounds(for: .cropBox)
        return .updateInk(tracker.update(for: drawing, pageIndex: 0, coordinates: try PageCoordinates(cropBox: cropBox, overlaySize: cropBox.size)))
    }

    /// A stroke on the first page's canvas that both devices have.
    private func writeStrokeBothDevicesHave(_ opened: PageWrittenOn, tool: PKInkingTool = PKInkingTool(.pen, color: .black, width: 3)) async throws {
        opened.canvas.tool = tool
        opened.canvas.drawing = PKDrawing(strokes: [stroke(atHeight: 100)])
        try await waitUntil("the stroke is recorded") { opened.canvas.recordedDrawing.strokes.count == 1 }
        try await opened.session.save()
        XCTAssertFalse(opened.session.hasUnsavedChanges)
    }

    /// The heights of the first page's strokes once the page the other device wrote is there.
    private func heightsOnThePageTaken(_ opened: PageWrittenOn) async throws -> [CGFloat] {
        try await waitUntil("the other device's page is taken") { opened.session.document.page(at: 0) !== opened.page }
        XCTAssertFalse(opened.session.hasExternalConflict)
        XCTAssertNil(opened.session.errorMessage)
        let strokes = try PDFSession.editableInk(on: XCTUnwrap(opened.session.document.page(at: 0))).drawing.strokes
        return strokes.map { stroke in stroke.renderBounds.midY.rounded() }
    }

    private static func frame(ofSelectionIn view: UIView) -> SelectionFrameView? {
        if let selectionFrame = view as? SelectionFrameView { return selectionFrame }
        // Not a lazy `compactMap`'s first, which looks into the view that has it several times, at every level.
        for subview in view.subviews {
            if let selectionFrame = frame(ofSelectionIn: subview) { return selectionFrame }
        }
        return nil
    }

    /// The other device writes a stroke on the first page, and its save reaches this vault.
    private func writeOnTheOtherDevice(_ opened: PageWrittenOn) async throws {
        let copy = opened.otherDevice.appendingPathComponent("Lecture.pdf")
        try FileManager.default.copyItem(at: opened.location, to: copy)
        let otherSession = try await PDFSession.open(copy)
        try otherSession.apply(inkAfterWhatIsThere(of: otherSession))
        try await otherSession.save()
        _ = try FileManager.default.replaceItemAt(opened.location, withItemAt: copy)
        await opened.workspace.checkOpenDocumentsForExternalChanges()
    }

    /// The page was replaced under the stroke, whose canvas then belonged to no page: the stroke was lost.
    func testAStrokeUnderWayWhenItsPageArrivesIsKeptBesideTheOtherDevicesStroke() async throws {
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let opened = try await openedForWriting()
        defer { opened.window.isHidden = true; opened.window.rootViewController = nil }
        let session = opened.session, canvas = opened.canvas
        let shown = canvas.convert(canvas.bounds, to: opened.window).intersection(opened.window.bounds)
        let line = SynthesizedStrokes.line(from: CGPoint(x: shown.midX - 80, y: shown.midY), to: CGPoint(x: shown.midX + 80, y: shown.midY))

        try await SynthesizedStrokes.draw(on: canvas, through: line, in: opened.window, midway: {
            XCTAssertTrue(canvas.hasInkInHand)
            try await self.writeOnTheOtherDevice(opened)
            XCTAssertNotNil(session.versionWaitingForInk.version, "The other device's version waits for the stroke.")
            XCTAssertTrue(session.document.page(at: 0) === opened.page, "The page stays under the stroke.")
        })
        try await waitUntil("the other device's page is taken") { session.document.page(at: 0) !== opened.page }

        XCTAssertNil(session.versionWaitingForInk.version)
        XCTAssertFalse(session.hasExternalConflict)
        let takenPage = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertEqual(try PDFSession.editableInk(on: takenPage).drawing.strokes.count, 2, "The other device's stroke and the one drawn here.")
        try await waitUntil("the page taken shows both strokes in its canvas") {
            guard let takenCanvas = opened.coordinator.canvasesByPage[ObjectIdentifier(takenPage)] else { return false }
            return !takenCanvas.isRestoringStoredInk && takenCanvas.drawing.strokes.count == 2
        }
        try await session.save()
        let reopened = try await PDFSession.open(opened.location)
        XCTAssertEqual(try PDFSession.editableInk(on: XCTUnwrap(reopened.document.page(at: 0))).drawing.strokes.count, 2)
    }

    /// PencilKit's own stroke is discarded while a held shape is stretched, so its report says nothing is being drawn.
    func testAHeldShapeBeingStretchedWhenItsPageArrivesIsKept() async throws {
        let opened = try await openedForWriting()
        defer { opened.window.isHidden = true; opened.window.rootViewController = nil }
        let canvas = opened.canvas
        try await writeStrokeBothDevicesHave(opened)
        // The canvas's coordinates, from a line of the page's own.
        let start = CGPoint(x: 80 * canvas.zoomScale, y: 400 * canvas.zoomScale), end = CGPoint(x: 280 * canvas.zoomScale, y: 400 * canvas.zoomScale)
        canvas.strokeTouchDidRest(afterStrokeThrough: SynthesizedStrokes.line(from: start, to: end))
        canvas.strokeTouchDidMove(to: CGPoint(x: end.x + 40, y: end.y), leftRestingPlace: true)
        XCTAssertTrue(canvas.isDraggingHeldShape)

        try await writeOnTheOtherDevice(opened)
        opened.session.takeVersionWaitingForInk()
        XCTAssertTrue(opened.session.document.page(at: 0) === opened.page, "The page stays under the shape.")
        canvas.strokeTouchDidEnd(wasCancelled: false)

        XCTAssertFalse(canvas.isDraggingHeldShape)
        let heights = try await heightsOnThePageTaken(opened)
        XCTAssertEqual(heights.count, 3)
        XCTAssertEqual(Array(heights.prefix(2)), [100, 200], "Both devices' stroke, the other device's, then the shape.")
        XCTAssertEqual(try XCTUnwrap(heights.last), 400, accuracy: 4)

        let takenPage = try XCTUnwrap(opened.session.document.page(at: 0))
        try await waitUntil("the page taken shows its ink in a canvas") { opened.coordinator.editingCanvas(for: takenPage)?.drawing.strokes.count == 3 }
        opened.session.undoAvailability.undo()
        XCTAssertNil(opened.session.errorMessage)
        XCTAssertEqual(opened.coordinator.editingCanvas(for: takenPage)?.drawing.strokes.count, 2, "Undo takes back the shape alone.")
    }

    /// The drag shows the page without the strokes it carries: taken then, the page got them back at their old place.
    func testADragOfTheLassosSelectionWhenItsPageArrivesIsKept() async throws {
        let opened = try await openedForWriting()
        defer { opened.window.isHidden = true; opened.window.rootViewController = nil }
        let canvas = opened.canvas
        try await writeStrokeBothDevicesHave(opened)
        canvas.selectsInk = true
        canvas.inkSelection.select([0])
        canvas.inkSelection.selectionDragDidBegin()
        try await writeOnTheOtherDevice(opened)
        opened.session.takeVersionWaitingForInk()
        XCTAssertTrue(opened.session.document.page(at: 0) === opened.page, "The page stays under the drag.")

        let selectionFrame = try XCTUnwrap(Self.frame(ofSelectionIn: opened.window))
        selectionFrame.frameChangeDidEnd?(selectionFrame.frame.offsetBy(dx: 0, dy: 300 * canvas.zoomScale))
        let heights = try await heightsOnThePageTaken(opened)
        XCTAssertEqual(heights.count, 2, "The stroke moved is not there twice.")
        XCTAssertEqual(heights.first, 200)
        XCTAssertEqual(try XCTUnwrap(heights.last), 400, accuracy: 2)
    }

    func testAnErasersPassWhenItsPageArrivesIsKept() async throws {
        let opened = try await openedForWriting()
        defer { opened.window.isHidden = true; opened.window.rootViewController = nil }
        let canvas = opened.canvas
        try await writeStrokeBothDevicesHave(opened)
        canvas.tool = PKEraserTool(.vector)
        opened.coordinator.canvasViewDidBeginUsingTool(canvas)
        try await writeOnTheOtherDevice(opened)
        canvas.drawing = PKDrawing()
        opened.session.takeVersionWaitingForInk()
        XCTAssertTrue(opened.session.document.page(at: 0) === opened.page, "The page stays under the eraser.")

        opened.coordinator.canvasViewDidEndUsingTool(canvas)
        let heights = try await heightsOnThePageTaken(opened)
        XCTAssertEqual(heights, [200], "The stroke erased here is gone, the other device's is there.")
    }

    /// PencilKit does not always report the end of a stroke the system cancelled: the health check takes the page.
    func testAStrokeWhoseEndNeverComesHoldsThePageBackNoLongerThanAStrokeLasts() async throws {
        let opened = try await openedForWriting()
        defer { opened.window.isHidden = true; opened.window.rootViewController = nil }
        opened.coordinator.canvasViewDidBeginUsingTool(opened.canvas)
        try await writeOnTheOtherDevice(opened)
        XCTAssertTrue(opened.session.document.page(at: 0) === opened.page)

        opened.canvas.toolUseBeginTime = PencilActivity.now - 60
        try await waitUntil("the page is taken") { opened.session.document.page(at: 0) !== opened.page }
        XCTAssertFalse(opened.session.hasExternalConflict)
    }

    func testAPageHeldBackIsTakenWhenItsViewLeavesTheScreen() async throws {
        let opened = try await openedForWriting()
        defer { opened.window.isHidden = true; opened.window.rootViewController = nil }
        opened.coordinator.canvasViewDidBeginUsingTool(opened.canvas)
        try await writeOnTheOtherDevice(opened)
        XCTAssertTrue(opened.session.document.page(at: 0) === opened.page)

        opened.coordinator.park()
        try await waitUntil("the page is taken") { opened.session.document.page(at: 0) !== opened.page }
    }

    /// Another device's version of the page waits for the ink: two strokes come before the history hears of either.
    func testTheSecondStrokeHeldBackFromTheHistoryBecomesItsShapeToo() throws {
        func wobblyLine(y: CGFloat) -> PKStroke {
            let points = (0...40).map { step in
                PKStrokePoint(location: CGPoint(x: 40 + CGFloat(step) * 5, y: y + (step.isMultiple(of: 2) ? 0.8 : -0.8)), timeOffset: TimeInterval(step) / 100,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: Double(y))),
                            transform: .identity, mask: nil, randomSeed: 5)
        }
        func isStraight(_ stroke: PKStroke) -> Bool {
            let heights = stroke.path.map { point in point.location.y }
            return (heights.max() ?? 0) - (heights.min() ?? 0) < 0.01 || stroke.path.count <= 2
        }
        let canvas = HistoryCanvasView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        canvas.drawing = PKDrawing(strokes: [wobblyLine(y: 100)])
        canvas.reportedDrawingHeldBack = canvas.drawingAfterShapeRecognition(shapeToolIsOn: true)
        XCTAssertTrue(isStraight(try XCTUnwrap(canvas.drawing.strokes.last)))

        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + [wobblyLine(y: 200)])
        canvas.reportedDrawingHeldBack = canvas.drawingAfterShapeRecognition(shapeToolIsOn: true)

        XCTAssertEqual(canvas.drawing.strokes.count, 2)
        XCTAssertTrue(isStraight(try XCTUnwrap(canvas.drawing.strokes.last)), "The second stroke becomes its line as the first did.")
        XCTAssertEqual(canvas.recordedDrawing.strokes.count, 0, "The history still hears of both at once.")
        canvas.recordedDrawing = canvas.drawing
        XCTAssertNil(canvas.reportedDrawingHeldBack)
    }
}
#endif
