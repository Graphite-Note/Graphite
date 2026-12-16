/**
 * File: PDFChangedOnAnotherDeviceHostedTests.swift
 * ------------------------------------------------
 * Layer: Tests
 * Description: Hosted test of a PDF written on another device while the iPad shows it: the page written on is taken from
 *              the other device's version, and the page shown beside it keeps its view, its canvas and its ink, undrawn,
 *              at the zoom it was at.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 16/12/2026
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
        let points = (0..<12).map { pointIndex in
            PKStrokePoint(location: CGPoint(x: 60 + CGFloat(pointIndex) * 10, y: 200), timeOffset: Double(pointIndex) / 120,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
        var tracker = PDFPageInkTracker(group: PDFInkGroups.newGroup(on: page))
        return .updateInk(tracker.update(for: PKDrawing(strokes: [stroke]), pageIndex: pageIndex, coordinates: coordinates))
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
}
#endif
