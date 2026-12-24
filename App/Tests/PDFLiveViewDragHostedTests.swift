/**
 * File: PDFLiveViewDragHostedTests.swift
 * --------------------------------------
 * Layer: Tests
 * Description: What is selected on a PDF's page, an area marked with the lasso or text, is what a drag out of the PDF
 *              carries, and let go over a note it becomes an embed of that part of the page where it was let go.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// The drag itself is the system's and is not synthesized: the tests ask the drag what a long press at a point would lift,
/// and hand the editor what the drop delivers.
@MainActor
final class PDFLiveViewDragHostedTests: XCTestCase {
    private var windows: [UIWindow] = []
    private var restorePreferences: [() -> Void] = []

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        for restore in restorePreferences { restore() }
        restorePreferences = []
    }

    // MARK: What a drag carries

    func testAnAreaMarkedWithTheLassoIsDraggedOut() async throws {
        var added: [PDFLinkPlace] = []
        let (session, view) = try await showSlides(isWriting: true, noteName: "Study note") { place in added.append(place) }
        let page = try XCTUnwrap(session.document.page(at: 0))
        let coordinator = try XCTUnwrap(view.annotationCoordinator)
        try await waitUntil("the page has a canvas") { coordinator.canvasesByPage[ObjectIdentifier(page)]?.drawingSize.width ?? 0 > 0 }
        let canvas = try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(page)])
        let drag = try XCTUnwrap(coordinator.liveViewDrag)
        canvas.selectsInk = true
        let area = CGRect(x: 100, y: 60, width: 300, height: 200)
        let middle = view.convert(CGPoint(x: area.midX, y: 540 - area.midY), from: page)
        XCTAssertNil(drag.part(at: middle), "Nothing is marked yet.")

        let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.maxX, y: area.maxY), CGPoint(x: area.minX, y: area.maxY)]
        canvas.inkSelection.selectContents(enclosedBy: corners.map { corner in CGPoint(x: corner.x * canvas.zoomScale, y: corner.y * canvas.zoomScale) })
        XCTAssertTrue(canvas.inkSelection.isShowingLassoedArea)
        let part = try XCTUnwrap(drag.part(at: middle))
        XCTAssertEqual(part.place.pageNumber, 1)
        let region = try XCTUnwrap(part.place.region)
        // The page's coordinates count up from its bottom left.
        for (side, expected) in [(region.minX, 100), (region.minY, 280), (region.width, 300), (region.height, 200)] {
            XCTAssertEqual(side, CGFloat(expected), accuracy: 1.5)
        }
        XCTAssertTrue(part.itemProvider.hasItemConformingToTypeIdentifier("public.png"), "Another app takes a picture.")
        XCTAssertNil(drag.part(at: view.convert(CGPoint(x: 700, y: 100), from: page)), "Beside the area nothing lifts.")

        let titles = canvas.inkSelection.areaMenuElements().map(\.title)
        XCTAssertEqual(titles.prefix(2), ["Take Screenshot", "Add Live View to “Study note”"])

        // A finger moved inside the area draws no new loop, which would end it.
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let window = try XCTUnwrap(view.window)
        let start = view.convert(middle, to: window)
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [start])
        await touches.slide(to: [CGPoint(x: start.x + 60, y: start.y + 30)], steps: 10)
        touches.end()
        XCTAssertTrue(canvas.inkSelection.isShowingLassoedArea)
        XCTAssertEqual(drag.part(at: middle)?.place, part.place)
    }

    func testTheMarkedAreaGoesAsWritingEnds() async throws {
        let (session, view) = try await showSlides(isWriting: true)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let coordinator = try XCTUnwrap(view.annotationCoordinator)
        try await waitUntil("the page has a canvas") { coordinator.canvasesByPage[ObjectIdentifier(page)]?.drawingSize.width ?? 0 > 0 }
        let canvas = try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(page)])
        canvas.selectsInk = true
        let corners = [CGPoint(x: 100, y: 60), CGPoint(x: 400, y: 60), CGPoint(x: 400, y: 260), CGPoint(x: 100, y: 260)]
        canvas.inkSelection.selectContents(enclosedBy: corners.map { corner in CGPoint(x: corner.x * canvas.zoomScale, y: corner.y * canvas.zoomScale) })
        XCTAssertTrue(canvas.inkSelection.isShowingLassoedArea)
        session.isWriting = false
        try await waitUntil("nothing is marked while reading") { !canvas.inkSelection.isShowingLassoedArea }
    }

    func testSelectedTextIsDraggedOutWhileReading() async throws {
        let (session, view) = try await showSlides(isWriting: false)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let drag = try XCTUnwrap(view.annotationCoordinator?.liveViewDrag)
        let dragsInUse = view.interactions.compactMap { interaction in interaction as? UIDragInteraction }.filter(\.isEnabled)
        XCTAssertEqual(dragsInUse, [try XCTUnwrap(drag.interaction)], "PDFKit's own drag of selected text would lift it too, and neither would be carried.")
        let selection = try XCTUnwrap(session.document.findString("Slide 1", withOptions: []).first)
        view.currentSelection = selection
        let bounds = selection.bounds(for: page)
        let onText = view.convert(CGPoint(x: bounds.midX, y: bounds.midY), from: page)
        let part = try XCTUnwrap(drag.part(at: onText))
        XCTAssertEqual(part.place.region, bounds.integral)
        XCTAssertTrue(drag.isOnSelectedText(onText))
        XCTAssertTrue(part.itemProvider.canLoadObject(ofClass: NSString.self), "Another app takes the text.")
        XCTAssertNil(drag.part(at: view.convert(CGPoint(x: 700, y: 100), from: page)))
        view.currentSelection = nil
        XCTAssertNil(drag.part(at: onText))
    }

    /// The handles of a short word reach over all of it, and took the touch before the drag could lift the word.
    func testTheMiddleOfAShortWordIsTheDragsAndItsEndsTheHandles() async throws {
        let (session, view) = try await showSlides(isWriting: false)
        let page = try XCTUnwrap(session.document.page(at: 0))
        let drag = try XCTUnwrap(view.annotationCoordinator?.liveViewDrag)
        let selection = try XCTUnwrap(session.document.findString("1", withOptions: []).first)
        view.currentSelection = selection
        let frame = view.convert(selection.bounds(for: page), from: page)
        XCTAssertLessThan(frame.width, 60, "The word is as short as the reach of its two handles.")
        XCTAssertTrue(drag.isOnSelectedText(CGPoint(x: frame.midX, y: frame.midY)))
        XCTAssertFalse(drag.isOnSelectedText(CGPoint(x: frame.minX + 1, y: frame.midY)), "The start is its handle's.")
        XCTAssertFalse(drag.isOnSelectedText(CGPoint(x: frame.maxX - 1, y: frame.midY)), "The end is its handle's.")

        // A touch on the middle is kept from the handles until it ends, and one on an end is theirs.
        let pages = try XCTUnwrap(view.documentView)
        XCTAssertTrue(pages.becomeFirstResponder())
        let handles = try XCTUnwrap(SelectionHandleGuard.handleGesture(of: pages), "PDFKit's pages have the system's selection handles.")
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let window = try XCTUnwrap(view.window)
        let touches = SynthesizedTouches(window: window)
        touches.begin(at: [view.convert(CGPoint(x: frame.midX, y: frame.midY), to: window)])
        try await waitUntil("the handles are held") { !handles.isEnabled }
        touches.end()
        try await waitUntil("the handles are free again") { handles.isEnabled }
        XCTAssertNotNil(view.currentSelection)

        let lift = try XCTUnwrap(drag.interaction)
        drag.handleGuard.holdHandles(of: pages)
        XCTAssertFalse(handles.isEnabled)
        drag.stop()
        XCTAssertTrue(handles.isEnabled, "A drag that stops leaves the handles as they were.")
        XCTAssertFalse(view.gestureRecognizers?.contains(drag.handleGuard) == true)
        XCTAssertFalse(view.interactions.contains { interaction in interaction === lift })
    }

    /// With a handle dragged off the text, PDFKit's pages kept an empty selection: its menu stayed and no other word could be selected.
    func testAnEmptiedSelectionIsEnded() async throws {
        let (session, view) = try await showSlides(isWriting: false)
        let pages = try XCTUnwrap(view.documentView)
        let text = try XCTUnwrap(pages as? any UITextInput)
        let selection = try XCTUnwrap(session.document.findString("Slide 1", withOptions: []).first)
        view.currentSelection = selection
        XCTAssertTrue(pages.becomeFirstResponder())
        view.endEmptiedSelection()
        XCTAssertNotNil(view.currentSelection, "Selected text stays selected.")
        XCTAssertTrue(pages.isFirstResponder)

        view.currentSelection = nil
        text.selectedTextRange = text.textRange(from: text.beginningOfDocument, to: text.beginningOfDocument)
        XCTAssertTrue(pages.isFirstResponder)
        view.endEmptiedSelection()
        XCTAssertFalse(pages.isFirstResponder)
        XCTAssertNil(view.currentSelection)
    }

    // MARK: Where it lands

    func testPartsLetGoOverANoteBecomeEmbedsOnLinesOfTheirOwn() async throws {
        let original = "Before\nAfter\n"
        let (session, editor) = try await openEditor(noteText: original)
        let coordinator = try XCTUnwrap(editor.textDropDelegate as? NativeMarkdownEditor.Coordinator)
        let actions = PDFLiveViewActions(embed: { place in "![[Slides.pdf#\(place.fragment)|Slides, p.\(place.pageNumber)]]" }, addToNote: nil, noteName: nil)
        let place = try XCTUnwrap(PDFLinkPlace(pageNumber: 2, region: CGRect(x: 10, y: 20, width: 30, height: 40)))
        let dragged = DraggedPDFPlace(place: place, actions: actions, sourceView: PDFView())
        editor.selectedRange = NSRange(location: 0, length: 0)

        coordinator.noteDrop(at: ("Before\n" as NSString).length, isOwnText: false, in: editor)
        coordinator.insertLiveViews(of: [dragged], in: editor)
        let item = DroppedTextItem(NSItemProvider(object: "Slide 2" as NSString))
        coordinator.textPasteConfigurationSupporting(editor, transform: item)
        coordinator.endIncomingDrop()

        XCTAssertEqual(item.result, .noResult, "The text itself is not inserted beside the embed.")
        try await waitUntil("the embed is in the note") { session.text.contains("![[") }
        XCTAssertEqual(session.text, "Before\n\n![[Slides.pdf#\(place.fragment)|Slides, p.2]]\n\nAfter\n")
        XCTAssertFalse(editor.takesDropAsLiveViews, "The next drop is its own.")
        editor.undoManager?.undo()
        try await waitUntil("one undo takes it away") { session.text == original }
    }

    // MARK: Hosting

    private func show(_ view: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { scene in scene as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        windows.append(window)
        return window
    }

    /// Slides of 960 by 540 points with their number as text at the top left.
    private func showSlides(isWriting: Bool, noteName: String? = nil,
                            addToNote: @escaping (PDFLinkPlace) -> Void = { _ in }) async throws -> (PDFSession, GraphitePDFDisplayView) {
        restorePreferences.append(HostedDevicePreferences.set(true, forKey: PDFAnnotationPreferenceKey.drawsWithFinger))
        let vault = try TemporaryVault.make(prefix: "PDFLiveViewDrag", for: self)
        let location = vault.location(of: "Slides.pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: location) { context in
            for number in 1...3 {
                context.beginPage()
                ("Slide \(number)" as NSString).draw(at: CGPoint(x: 80, y: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 40)])
            }
        }
        let session = try await PDFSession.open(location)
        session.isWriting = isWriting
        let liveView = PDFLiveViewActions(embed: { place in place.fragment }, addToNote: noteName == nil ? nil : addToNote, noteName: noteName)
        let linkActions = PDFLinkActions(copyLink: { _ in }, copyTextLink: { _ in }, copyQuote: { _ in }, quoteInNote: nil, noteName: noteName, liveView: liveView)
        let window = try show(NavigationStack { PDFPane(session: session, linkActions: linkActions, resolveConflict: { _ in }) })
        try await waitUntil("the PDF shows") { (session.pdfView as? GraphitePDFDisplayView)?.window === window }
        let view = try XCTUnwrap(session.pdfView as? GraphitePDFDisplayView)
        try await waitUntil("the pages are laid out") { (view.pagesScrollView?.contentSize.height ?? 0) > 0 && view.pendingInitialPage == nil }
        return (session, view)
    }

    private func openEditor(noteText: String) async throws -> (MarkdownSession, MarkdownTextView) {
        let directory = try TemporaryVault.make(prefix: "PDFLiveViewDrop", files: ["Note.md": noteText], for: self).root
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        let path = try VaultPath("Note.md")
        await workspace.open(path, placement: .currentTab)
        let tab = try XCTUnwrap(workspace.layout.tabID(showing: path))
        let session = try XCTUnwrap(workspace.document(for: tab).markdownSession)
        session.viewMode = .source
        let window = try show(NavigationStack {
            WorkspacePanes(workspace: workspace, showsLinksInspector: .constant(false), create: { _ in }, showQuickSwitcher: {})
        })
        func editor(in view: UIView) -> MarkdownTextView? {
            if let textView = view as? MarkdownTextView, textView.window != nil, textView.text == noteText { return textView }
            return view.subviews.lazy.compactMap { child in editor(in: child) }.first
        }
        try await waitUntil("the editor shows") { editor(in: window)?.bounds.width ?? 0 > 0 }
        let shownEditor = try XCTUnwrap(editor(in: window))
        shownEditor.becomeFirstResponder()
        return (session, shownEditor)
    }
}
#endif
