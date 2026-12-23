/**
 * File: PDFTextBoxEndTypingHostedTests.swift
 * ------------------------------------------
 * Layer: Tests
 * Description: Hosted iPad tests of the end of typing in a PDF text box, by the bar's Done and by another tool on the
 *              fixed bar: the text typed is kept and the main thread comes back (HUNT-367). Also when another device
 *              wrote on the page meanwhile (HUNT-841), and in a box another application made.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

/// Typing ended in a SwiftUI update of the pane had the text view give up first responder
/// there, which recursed in UIKit without end and froze the app (HUNT-367). Each test ends
/// typing as a person does and waits on the main thread, which a freeze never gives back.
@MainActor
final class PDFTextBoxEndTypingHostedTests: XCTestCase {
    private var windows: [UIWindow] = []
    private var restoreToolbox: (() -> Void)?
    /// The pane's preferences, a suite of its own holding the fixed bar the physical iPad uses.
    private let preferencesSuiteName = "PDFTextBoxEndTypingHostedTests.\(UUID().uuidString)"

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        restoreToolbox?()
        restoreToolbox = nil
        UserDefaults(suiteName: preferencesSuiteName)?.removePersistentDomain(forName: preferencesSuiteName)
    }

    func testDoneEndsTypingKeepsTheTextAndGivesTheMainThreadBack() async throws {
        try await typeThenEnd("Ended with Done") { session, _ in session.textBoxActivity = .idle }
    }

    func testAnotherToolOnTheBarEndsTypingKeepsTheTextAndGivesTheMainThreadBack() async throws {
        try await typeThenEnd("Ended by the pen") { _, toolbox in toolbox.use(.ink) }
    }

    func testEndingTypingWithNothingTypedLeavesNoBoxAndGivesTheMainThreadBack() async throws {
        try await typeThenEnd(nil) { session, _ in session.textBoxActivity = .idle }
    }

    /// Another device's note on the page puts a new copy of the page in the document, and what was typed in the open box from
    /// then on was refused with "This page no longer exists" and lost (HUNT-841).
    func testTextTypedAfterAnotherDeviceWroteOnThePageIsKept() async throws {
        let typing = try await startTyping()
        let session = typing.session
        typing.textView.insertText("First")
        let pageBefore = try XCTUnwrap(session.document.page(at: 0))

        try await session.save()
        let otherDevice = try await PDFSession.open(session.location)
        try otherDevice.addNote(PDFNote(contents: "Elsewhere", iconBounds: CGRect(x: 300, y: 100, width: 24, height: 24)),
                                on: try XCTUnwrap(otherDevice.document.page(at: 0)))
        try await otherDevice.save()
        let otherVersion = try await PDFSession.open(session.location)
        let fileChange = await session.change(toReadingOf: otherVersion)
        XCTAssertTrue(session.takePagesChanged(in: otherVersion, change: fileChange), "\(fileChange)")
        let pageNow = try XCTUnwrap(session.document.page(at: 0))
        XCTAssertFalse(pageNow === pageBefore, "The page typed on is gone.")
        XCTAssertTrue(session.textBoxActivity.isEditing, "Typing goes on.")

        typing.textView.insertText(" and second")
        session.textBoxActivity = .idle
        try await waitUntil("typing ends and the text view goes") { !session.textBoxActivity.isEditing && typing.textView.window == nil }
        XCTAssertNil(session.errorMessage)
        XCTAssertEqual(session.textBoxes(on: pageNow).map(\.plainText), ["First and second"], "One box, with what was typed since.")
        try await session.save()
        let savedPage = try XCTUnwrap(PDFDocument(url: session.location)?.page(at: 0))
        XCTAssertEqual(savedPage.annotations.compactMap(PDFNote.init(annotation:)).map(\.contents), ["Elsewhere"], "The other device's note stays.")
        XCTAssertEqual(savedPage.annotations.filter { annotation in annotation.type == PDFTextBox.annotationTypeName }.map(\.contents), ["First and second"])
    }

    /// The former text of another application's box showed under the text being typed. The box is hidden while it is typed
    /// in, and only then.
    func testABoxOfAnotherApplicationIsHiddenOnlyWhileItIsTypedIn() async throws {
        let location = try notebookWithBoxesOfAnotherApplication()
        let pane = try await openPaneWithTextTool(location)
        let (session, canvas) = (pane.session, pane.canvas)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let annotations = page.annotations.filter { annotation in annotation.type == PDFTextBox.annotationTypeName }
        XCTAssertEqual(annotations.map(\.contents), ["Lower", "Upper"])
        XCTAssertEqual(annotations.map(\.shouldDisplay), [true, true])
        let boxesBefore = session.textBoxes(on: page)
        let version = session.changeVersion
        let pdfView = try XCTUnwrap(session.pdfView)
        func tapPage(at pagePoint: CGPoint) { canvas.textToolTapped?(pdfView.convert(pdfView.convert(pagePoint, from: page), to: nil)) }
        let upperBox = CGPoint(x: annotations[1].bounds.midX, y: annotations[1].bounds.midY)

        // Left with Done, and by a tap beside the box.
        let waysToLeave: [() -> Void] = [{ session.textBoxActivity = .idle }, { tapPage(at: CGPoint(x: upperBox.x, y: 300)) }]
        for leave in waysToLeave {
            tapPage(at: upperBox)
            try await waitUntil("typing starts") { session.textBoxActivity.isEditing }
            XCTAssertEqual(annotations.map(\.shouldDisplay), [true, false], "The box typed in alone is hidden.")
            leave()
            try await waitUntil("the box shows again") { annotations[1].shouldDisplay }
            XCTAssertFalse(session.textBoxActivity.isEditing)
        }

        // Its page leaves the screen while it is typed in, and comes back.
        tapPage(at: upperBox)
        try await waitUntil("typing starts") { session.textBoxActivity.isEditing }
        let coordinator = try XCTUnwrap((pdfView as? GraphitePDFDisplayView)?.annotationCoordinator)
        let overlay = try XCTUnwrap(canvas.overlayView)
        coordinator.pdfView(pdfView, willEndDisplayingOverlayView: overlay, for: page)
        XCTAssertEqual(annotations.map(\.shouldDisplay), [true, true])
        coordinator.pdfView(pdfView, willDisplayOverlayView: overlay, for: page)
        XCTAssertEqual(annotations.map(\.shouldDisplay), [true, false])

        // The pane goes away, as when its tab is closed.
        pane.controller.rootView = AnyView(EmptyView())
        try await waitUntil("the box shows again") { annotations[1].shouldDisplay }
        XCTAssertEqual(session.textBoxes(on: page), boxesBefore)
        XCTAssertEqual(session.changeVersion, version, "Nothing typed is no step.")
    }

    func testTextTypedInABoxOfAnotherApplicationIsSavedShown() async throws {
        let location = try notebookWithBoxesOfAnotherApplication()
        let pane = try await openPaneWithTextTool(location)
        let session = pane.session
        let page = try XCTUnwrap(session.document.page(at: 0))
        let pdfView = try XCTUnwrap(session.pdfView)
        let upperBox = try XCTUnwrap(page.annotations.last { annotation in annotation.type == PDFTextBox.annotationTypeName }).bounds
        pane.canvas.textToolTapped?(pdfView.convert(pdfView.convert(CGPoint(x: upperBox.midX, y: upperBox.midY), from: page), to: nil))
        try await waitUntil("typing starts") { session.textBoxActivity.isEditing }
        let textView = try XCTUnwrap(descendants(of: pane.controller.view, matching: PDFTextBoxEditingView.self).first)
        textView.selectAll(nil)
        textView.insertText("Typed")

        func savedBoxes() throws -> [PDFAnnotation] {
            try XCTUnwrap(PDFDocument(url: location)?.page(at: 0)).annotations.filter { annotation in annotation.type == PDFTextBox.annotationTypeName }
        }
        try await session.save()
        XCTAssertEqual(try savedBoxes().map(\.contents), ["Lower", "Typed"])
        XCTAssertEqual(try savedBoxes().map(\.shouldDisplay), [true, true], "Saved while it is typed in, the box is not hidden in the file.")
        session.textBoxActivity = .idle
        try await waitUntil("typing ends") { !session.textBoxActivity.isEditing && textView.window == nil }
        try await session.save()
        XCTAssertEqual(try savedBoxes().map(\.shouldDisplay), [true, true])

        // Undo gives the box back without a name.
        session.undoAvailability.undo()
        XCTAssertEqual(session.textBoxes(on: page).map(\.plainText), ["Lower", "Upper"])
        let restored = try XCTUnwrap(page.annotations.last { annotation in annotation.type == PDFTextBox.annotationTypeName })
        let isDrawnByOverlay = pane.canvas.overlayView?.objectsOverInkView.drawsBox(named: "") == true
        XCTAssertNotEqual(restored.shouldDisplay, isDrawnByOverlay, "It is drawn once: by PDFKit, or over the ink.")
    }

    private struct Typing {
        let session: PDFSession
        let toolbox: PencilToolbox
        let canvas: PDFPageCanvasView
        let textView: UITextView
    }

    /// Starts a box with the fixed bar's text tool in a notebook of one page.
    private func startTyping() async throws -> Typing {
        let pane = try await openPaneWithTextTool(try blankNotebook())
        let (session, canvas) = (pane.session, pane.canvas)
        let tapPoint = canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.height / 3), to: nil)
        canvas.textToolTapped?(tapPoint)
        try await waitUntil("typing starts") { session.textBoxActivity.isEditing }
        let textView = try XCTUnwrap(descendants(of: pane.controller.view, matching: UITextView.self).first { textView in textView.isFirstResponder })
        return Typing(session: session, toolbox: pane.toolbox, canvas: canvas, textView: textView)
    }

    private struct Pane {
        let session: PDFSession
        let toolbox: PencilToolbox
        let canvas: PDFPageCanvasView
        let controller: UIHostingController<AnyView>
    }

    /// Opens a notebook of one page with the fixed bar's text tool in hand.
    private func openPaneWithTextTool(_ location: URL) async throws -> Pane {
        let toolbox = PencilToolbox.shared
        let toolBefore = toolbox.toolInUse
        restoreToolbox = { toolbox.use(toolBefore) }
        let preferences = try XCTUnwrap(UserDefaults(suiteName: preferencesSuiteName))
        preferences.set(PencilToolbarStyle.fixed.rawValue, forKey: PencilToolbarStyle.preferenceKey)
        toolbox.use(.text)
        let session = try await PDFSession.open(location)
        let controller = try host(AnyView(NavigationStack { PDFPane(session: session, resolveConflict: { _ in }) }.defaultAppStorage(preferences)))
        let canvas = try await editingCanvas(for: try XCTUnwrap(session.document.page(at: 0)), in: session)
        try await waitUntil("the canvas takes the text tool's taps") { canvas.textToolTapped != nil }
        return Pane(session: session, toolbox: toolbox, canvas: canvas, controller: controller)
    }

    /// Starts a box, types `text` (or nothing), ends typing with `end`, and checks the main thread returns, the text view is
    /// gone and the text is kept.
    private func typeThenEnd(_ text: String?, end: (PDFSession, PencilToolbox) -> Void) async throws {
        let typing = try await startTyping()
        let (session, canvas, textView) = (typing.session, typing.canvas, typing.textView)
        let page = try XCTUnwrap(session.document.page(at: 0))
        if let text { textView.insertText(text) }

        end(session, typing.toolbox)
        // A freeze keeps the main thread, so this never gets its turn and the test times out.
        try await waitUntil("typing ends and the text view goes") { !session.textBoxActivity.isEditing && textView.window == nil }
        XCTAssertFalse(textView.isFirstResponder)
        XCTAssertNil(session.errorMessage)

        let typedBoxes = session.textBoxes(on: page).filter { box in !box.plainText.isEmpty }
        guard let text else {
            XCTAssertTrue(typedBoxes.isEmpty, "Nothing typed leaves no box.")
            return
        }
        XCTAssertEqual(typedBoxes.map(\.plainText), [text], "The text typed is kept.")
        try await session.save()
        let savedPage = try XCTUnwrap(PDFDocument(url: session.location)?.page(at: 0))
        XCTAssertTrue(savedPage.annotations.contains { annotation in
            annotation.type == PDFTextBox.annotationTypeName && annotation.contents == text
        }, "The saved file has the box with its text.")
        // The page still answers: a second box can be started and ended.
        canvas.textToolTapped?(canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.height * 2 / 3), to: nil))
        try await waitUntil("typing starts again") { session.textBoxActivity.isEditing }
        session.textBoxActivity = .idle
        try await waitUntil("typing ends again") { !session.textBoxActivity.isEditing }
    }

    private func blankNotebook() throws -> URL {
        let location = try TemporaryVault.make(prefix: "TextBoxEndTyping", for: self).root.appendingPathComponent("Notebook.pdf")
        try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 1).write(to: location)
        return location
    }

    /// A notebook whose page has two text boxes as another application writes them, without `/NM`: "Lower" at y 400 and
    /// "Upper" at y 500.
    private func notebookWithBoxesOfAnotherApplication() throws -> URL {
        let location = try blankNotebook()
        let document = try XCTUnwrap(PDFDocument(url: location))
        let page = try XCTUnwrap(document.page(at: 0))
        for (text, verticalPosition) in [("Lower", 400.0), ("Upper", 500.0)] {
            let annotation = PDFAnnotation(bounds: CGRect(x: 100, y: verticalPosition, width: 150, height: 30), forType: .freeText, withProperties: nil)
            annotation.contents = text
            page.addAnnotation(annotation)
        }
        try XCTUnwrap(document.dataRepresentation()).write(to: location)
        return location
    }

    private func host(_ rootView: AnyView) throws -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: rootView)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        windows.append(window)
        return controller
    }

    private func editingCanvas(for page: PDFPage, in session: PDFSession) async throws -> PDFPageCanvasView {
        func coordinator() -> PDFAnnotationCoordinator? { (session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator }
        try await waitUntil { coordinator()?.editingCanvas(for: page) != nil }
        return try XCTUnwrap(coordinator()?.editingCanvas(for: page))
    }

    private func descendants<View: UIView>(of view: UIView, matching type: View.Type) -> [View] {
        view.subviews.flatMap { subview in [subview as? View].compactMap { $0 } + descendants(of: subview, matching: type) }
    }
}
#endif
