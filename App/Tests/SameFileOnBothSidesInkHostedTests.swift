/**
 * File: SameFileOnBothSidesInkHostedTests.swift
 * ---------------------------------------------
 * Layer: Tests
 * Description: Hosted tests of one PDF written on from both sides of a split on the iPad: each side's canvas shows
 *              the ink drawn on the other, a stroke on either side keeps the other side's, the page's ink
 *              annotations stay hidden while any side's canvas shows them, and pages turned, added, moved or
 *              removed are laid out and drawn on both sides.
 *
 * Authors: Bahey Shalash
 * Version: 0.4
 * Date: 15/12/2026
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

/// Docs/Same-file-on-both-sides-todo.md section 3: Split Right on a PDF being written on shows it on both sides, one
/// session with a view and Pencil canvases per side. Nothing here plays sound.
@MainActor
final class SameFileOnBothSidesInkHostedTests: XCTestCase {
    private var scene: UIWindowScene {
        get throws { try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first) }
    }

    private func pen() -> PencilToolSelection {
        var preset = InkPreset(ink: .monoline)
        preset.width = 2
        return PencilToolSelection(kind: .ink, preset: preset, erasesWholeStrokes: true, eraserWidth: 6, isRulerActive: false)
    }

    /// A vault with a lecture's PDF, open and written on, split so that both sides show it.
    private func splitWorkspace(named name: String) async throws -> (WorkspaceModel, PDFSession, left: TabDocument, right: TabDocument) {
        let directory = try TemporaryVault.make(prefix: name, for: self).root
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 4)
            .write(to: directory.appendingPathComponent("Lecture.pdf"))
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let lecture = try VaultPath("Lecture.pdf")
        await workspace.open(lecture)
        let session = try XCTUnwrap(workspace.pdfSession)
        session.isWriting = true
        workspace.splitRight()
        let tabs = workspace.layout.groups.compactMap { group in workspace.layout.tabID(showing: lecture, inGroup: group.id) }
        XCTAssertEqual(tabs.count, 2, "Split Right shows the PDF on the new side.")
        let leftTab = try XCTUnwrap(tabs.first), rightTab = try XCTUnwrap(tabs.last)
        await workspace.loadDocumentIfNeeded(for: rightTab)
        let left = workspace.document(for: leftTab), right = workspace.document(for: rightTab)
        XCTAssertTrue(right.pdfSession === session, "Both sides share the open PDF.")
        return (workspace, session, left, right)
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

    /// One side's first page's canvas and its PDF view, once the canvas shows the page's ink.
    private func shownCanvas(of side: TabDocument, session: PDFSession, in window: UIWindow, _ label: String)
        async throws -> (PDFPageCanvasView, GraphitePDFDisplayView) {
        try await waitUntil("the \(label) side's PDF shows") { (side.pdfViewer.view as? GraphitePDFDisplayView)?.window === window }
        let pdfView = try XCTUnwrap(side.pdfViewer.view as? GraphitePDFDisplayView)
        let coordinator = try XCTUnwrap(pdfView.annotationCoordinator)
        let page = try XCTUnwrap(session.document.page(at: 0))
        try await waitUntil("the \(label) side is written on") { coordinator.isWriting }
        try await waitUntil("the \(label) side's first page has its canvas") {
            guard let canvas = coordinator.canvasesByPage[ObjectIdentifier(page)] else { return false }
            return canvas.window === window && !canvas.isRestoringStoredInk && canvas.delegate === coordinator && canvas.bounds.width > 0
        }
        let canvas = try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(page)])
        try await SynthesizedStrokes.waitForCanvasToDrawAtTheZoom(of: canvas, in: pdfView)
        return (canvas, pdfView)
    }

    /// A short line across the middle of a side's view, `offset` points below it.
    private func line(across pdfView: PDFView, offset: CGFloat, in window: UIWindow) -> [CGPoint] {
        let middle = pdfView.convert(CGPoint(x: pdfView.bounds.midX, y: pdfView.bounds.midY), to: window)
        return SynthesizedStrokes.line(from: CGPoint(x: middle.x - 80, y: middle.y + offset), to: CGPoint(x: middle.x + 80, y: middle.y + offset), steps: 40)
    }

    private func recordedStrokeCount(on page: PDFPage, of session: PDFSession) throws -> Int {
        session.writePendingInkRecords()
        guard let editableGroup = PDFInkGroups.editableGroup(on: page) else { return 0 }
        return try XCTUnwrap(PDFPageInkTracker.restoring(editableGroup)?.drawing, "The page's record decodes").strokes.count
    }

    func testInkDrawnOnEitherSideShowsOnTheOtherAndKeepsItsStrokes() async throws {
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let (workspace, session, leftSide, rightSide) = try await splitWorkspace(named: "SameFileInk")
        let window = try host(workspace)
        defer { window.isHidden = true; window.rootViewController = nil }
        let (leftCanvas, leftView) = try await shownCanvas(of: leftSide, session: session, in: window, "left")
        let (rightCanvas, rightView) = try await shownCanvas(of: rightSide, session: session, in: window, "right")
        XCTAssertFalse(leftView === rightView, "Each side has a view of its own.")
        XCTAssertFalse(leftCanvas === rightCanvas)
        let page = try XCTUnwrap(session.document.page(at: 0))

        // A stroke on the left shows on the right once the right reads the page's ink again.
        leftCanvas.takeTool(from: PKToolPicker(), fixedTool: pen())
        let first = try await SynthesizedStrokes.draw(on: leftCanvas, through: line(across: leftView, offset: -60, in: window), in: window)
        XCTAssertNotNil(first, "The stroke is drawn on the left.")
        try await waitUntil("the right side's canvas shows the left side's stroke") { rightCanvas.drawing.strokes.count == 1 }
        XCTAssertEqual(leftCanvas.drawing.strokes.count, 1)

        // A stroke on the right keeps the left's: both sides and the page's record end with both.
        rightCanvas.takeTool(from: PKToolPicker(), fixedTool: pen())
        let second = try await SynthesizedStrokes.draw(on: rightCanvas, through: line(across: rightView, offset: 60, in: window), in: window)
        XCTAssertNotNil(second, "The stroke is drawn on the right.")
        XCTAssertEqual(rightCanvas.drawing.strokes.count, 2)
        try await waitUntil("the left side's canvas shows the right side's stroke") { leftCanvas.drawing.strokes.count == 2 }
        XCTAssertEqual(try recordedStrokeCount(on: page, of: session), 2, "The page's record holds both sides' strokes.")

        // Undo and redo reach both sides, the left side's stroke undone too from the right, where it was read in.
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 100)
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage)
        try await waitUntil("the right side's stroke is undone on both sides") { rightCanvas.drawing.strokes.count == 1 && leftCanvas.drawing.strokes.count == 1 }
        session.undoAvailability.undo()
        XCTAssertNil(session.errorMessage, "The left side's stroke is found among the strokes the right side read.")
        try await waitUntil("the left side's stroke is undone on both sides") { rightCanvas.drawing.strokes.isEmpty && leftCanvas.drawing.strokes.isEmpty }
        session.undoAvailability.redo()
        session.undoAvailability.redo()
        XCTAssertNil(session.errorMessage)
        try await waitUntil("both strokes are back on both sides") { rightCanvas.drawing.strokes.count == 2 && leftCanvas.drawing.strokes.count == 2 }
        XCTAssertEqual(try recordedStrokeCount(on: page, of: session), 2)

        // Both canvases show the page's ink, so its annotations stay hidden under them; with one side gone they stay hidden
        // under the other.
        let inkAnnotations = page.annotations.filter { annotation in annotation.type == "Ink" }
        XCTAssertFalse(inkAnnotations.isEmpty, "The strokes are written to the page.")
        XCTAssertTrue(inkAnnotations.allSatisfy { annotation in !annotation.shouldDisplay }, "Hidden while the canvases show the ink.")
        let rightTab = try XCTUnwrap(workspace.layout.groups.last.flatMap { group in workspace.layout.tabID(showing: try VaultPath("Lecture.pdf"), inGroup: group.id) })
        await workspace.closeTab(rightTab)
        try await waitUntil("the right side's view is gone") { rightView.window == nil }
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 300)
        XCTAssertTrue(page.annotations.filter { annotation in annotation.type == "Ink" }.allSatisfy { annotation in !annotation.shouldDisplay },
                      "The left side's canvas still shows the ink, so the annotations stay hidden.")
        XCTAssertEqual(leftCanvas.drawing.strokes.count, 2)
        try await session.save()
        XCTAssertFalse(session.hasUnsavedChanges)
    }

    /// HUNT-427: a pause in one side's writing has the other side read the page once, the writing side's record archived
    /// away from the main actor, and the record written then is no change of ink the other side reads again for; a side
    /// kept for its hidden tab reads nothing until it shows again, and then what changed meanwhile.
    func testThePauseAfterAStrokeReadsTheOtherSideOnceArchivesAwayFromTheMainActorAndAKeptSideWaits() async throws {
        let restoreFingers = SynthesizedStrokes.letFingersDraw()
        defer { restoreFingers() }
        let (workspace, session, leftSide, rightSide) = try await splitWorkspace(named: "SameFileInkReads")
        let window = try host(workspace)
        defer { window.isHidden = true; window.rootViewController = nil }
        let (leftCanvas, leftView) = try await shownCanvas(of: leftSide, session: session, in: window, "left")
        let (rightCanvas, rightView) = try await shownCanvas(of: rightSide, session: session, in: window, "right")
        let left = try XCTUnwrap(leftView.annotationCoordinator), right = try XCTUnwrap(rightView.annotationCoordinator)
        let page = try XCTUnwrap(session.document.page(at: 0))
        leftCanvas.takeTool(from: PKToolPicker(), fixedTool: pen())

        let decodesBefore = right.storedInkDecodeCount
        let first = try await SynthesizedStrokes.draw(on: leftCanvas, through: line(across: leftView, offset: -60, in: window), in: window)
        XCTAssertNotNil(first)
        try await waitUntil("the right side reads the left side's stroke") { rightCanvas.drawing.strokes.count == 1 }
        // Long enough for a second read, which the record written by the first was announced as.
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 900)
        XCTAssertEqual(right.storedInkDecodeCount, decodesBefore + 1, "One read of the page for one pause; the record written for it changed no stroke.")
        XCTAssertEqual(left.mainActorRecordArchiveCount, 0, "The left side's record was archived away from the main actor.")
        XCTAssertFalse(PDFInkGroups.editableGroup(on: page) == nil, "The record was written for the read.")

        // Kept for its hidden tab, the right side reads nothing; shown again, it reads the stroke drawn meanwhile.
        right.park()
        let decodesWhileKept = right.storedInkDecodeCount
        let second = try await SynthesizedStrokes.draw(on: leftCanvas, through: line(across: leftView, offset: 60, in: window), in: window)
        XCTAssertNotNil(second)
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 900)
        XCTAssertEqual(right.storedInkDecodeCount, decodesWhileKept, "A kept side is not told of the other side's ink.")
        XCTAssertEqual(rightCanvas.drawing.strokes.count, 1)
        right.resume()
        try await waitUntil("the right side reads the stroke drawn while it was kept") { rightCanvas.drawing.strokes.count == 2 }

        // Kept while it waits for the pause to read the other side's stroke, it reads that stroke once shown again.
        let third = try await SynthesizedStrokes.draw(on: leftCanvas, through: line(across: leftView, offset: 0, in: window), in: window)
        XCTAssertNotNil(third)
        right.park()
        try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 600)
        right.resume()
        try await waitUntil("the right side reads the stroke it was waiting to read when it was kept") { rightCanvas.drawing.strokes.count == 3 }
        XCTAssertNil(session.errorMessage)
    }

    /// Pages turned, added or removed are laid out on both sides. PDFKit tells only the view given the document last of
    /// these, so the other side kept every page where it was and drew an old page in a new one's place.
    func testPageChangesAreLaidOutOnBothSides() async throws {
        let (workspace, session, leftSide, rightSide) = try await splitWorkspace(named: "SameFilePages")
        let window = try host(workspace)
        defer { window.isHidden = true }
        try await waitUntil("both sides' PDFs show") {
            [leftSide, rightSide].allSatisfy { side in (side.pdfViewer.view as? GraphitePDFDisplayView)?.window === window }
        }
        let views = try [leftSide, rightSide].map { side in try XCTUnwrap(side.pdfViewer.view) }
        /// The height of all the pages as `view` lays them out, for each point of its width: both sides fit the pages to
        /// their width, which can differ by a point or two. Without the change, the side not told kept the earlier
        /// pages' layout and so a figure of its own.
        func laidOutHeightPerWidth(of view: PDFView) throws -> CGFloat {
            view.layoutIfNeeded()
            let documentView = try XCTUnwrap(view.documentView)
            return documentView.frame.height / max(documentView.frame.width, 1)
        }
        try session.rotatePages([1], clockwise: true)
        try session.duplicatePages([1])
        let afterAdding = try views.map(laidOutHeightPerWidth(of:))
        XCTAssertEqual(afterAdding[0], afterAdding[1], accuracy: afterAdding[1] * 0.01, "Both sides lay out the five pages alike.")

        try await session.deletePages(at: [1, 2])
        let afterDeleting = try views.map(laidOutHeightPerWidth(of:))
        XCTAssertEqual(afterDeleting[0], afterDeleting[1], accuracy: afterDeleting[1] * 0.01, "Both sides lay out the three pages left.")
    }

    /// A page deleted, moved or added on one side leaves both sides drawing the PDF's pages in its order: PDFKit kept
    /// one view's page views on the pages as they were until the view was given the document again.
    func testBothSidesDrawThePagesAfterPagesAreDeletedMovedOrAdded() async throws {
        let (workspace, session, leftSide, rightSide) = try await splitWorkspace(named: "SameFilePageOrder")
        let window = try host(workspace)
        defer { window.isHidden = true }
        try await waitUntil("both sides' PDFs show") {
            [leftSide, rightSide].allSatisfy { side in (side.pdfViewer.view as? GraphitePDFDisplayView)?.window === window }
        }
        let views = try [leftSide, rightSide].map { side in try XCTUnwrap(side.pdfViewer.view) }
        /// The pages `view` draws, top to bottom: PDFKit's page views (made for the pages on screen and near it), read by
        /// key as they are not public.
        func pagesDrawn(by view: PDFView) -> [PDFPage] {
            view.layoutIfNeeded()
            view.documentView?.layoutIfNeeded()
            return (view.documentView?.subviews ?? []).sorted { $0.frame.minY < $1.frame.minY }.compactMap { pageView in
                pageView.responds(to: NSSelectorFromString("page")) ? pageView.value(forKey: "page") as? PDFPage : nil
            }
        }
        /// Whether every side draws pages of the PDF as it is now, one after the other in its order.
        func bothSidesDrawThePagesInOrder() -> Bool {
            views.allSatisfy { view in
                let pageIndices = pagesDrawn(by: view).map(session.document.index(for:))
                guard let firstPageIndex = pageIndices.first, firstPageIndex != NSNotFound else { return false }
                return pageIndices == Array(firstPageIndex..<firstPageIndex + pageIndices.count)
            }
        }
        XCTAssertFalse(views.contains { pagesDrawn(by: $0).isEmpty }, "PDFKit's page views name the pages they draw.")

        try await session.deletePages(at: [0])
        XCTAssertTrue(bothSidesDrawThePagesInOrder(), "No side draws the page deleted.")
        try session.movePage(from: 0, to: 2)
        XCTAssertTrue(bothSidesDrawThePagesInOrder(), "Both sides draw the pages in their new order.")
        try session.duplicatePages([1])
        XCTAssertTrue(bothSidesDrawThePagesInOrder(), "Both sides draw the page added.")
        session.undoManager.undo()
        session.undoManager.undo()
        XCTAssertTrue(bothSidesDrawThePagesInOrder(), "Undo shows on both sides.")
        XCTAssertTrue([leftSide, rightSide].allSatisfy { side in side.pdfViewer.view?.window === window }, "Both sides still show the PDF.")
    }
}
#endif
