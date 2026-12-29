/**
 * File: PDFsSideBySideHostedTests.swift
 * -------------------------------------
 * Layer: Tests
 * Description: Two PDFs side by side: a tool for each side, part of one copied or dragged onto the other, the page
 *              number that asks for a page, and a page that takes no line of Apple Pencil put right.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 29/12/2026
 */
#if os(iOS)
import XCTest
import SwiftUI
import PDFKit
import PencilKit
import GraphiteApple
import GraphiteCore
import GraphiteIndex
@testable import GraphiteUI

/// Reported from an iPad with two PDFs side by side and the fixed bar (Graphite-Note/Graphite#403). Nothing here plays sound.
@MainActor
final class PDFsSideBySideHostedTests: XCTestCase {
    private var windows: [UIWindow] = []

    override func setUp() async throws {
        // A copy left on the system's pasteboard is offered to later tests' taps.
        try usePrivateLassoPasteboard()
    }

    override func tearDown() async throws {
        for window in windows { window.isHidden = true; window.rootViewController = nil }
        windows = []
        try? PencilBarPlacementHostedTests.setAccessibilityRuntimeEnabled(false)
    }

    // MARK: Tools

    func testAToolTakenUpOnOneSideIsNotTakenUpOnTheOther() async throws {
        let (window, left, right) = try await showTwoPDFs()
        let leftCoordinator = try XCTUnwrap(left.annotationCoordinator), rightCoordinator = try XCTUnwrap(right.annotationCoordinator)
        let leftToolbox = leftCoordinator.toolbox, rightToolbox = rightCoordinator.toolbox
        XCTAssertFalse(leftToolbox === rightToolbox)
        XCTAssertTrue(leftToolbox.toolSet === rightToolbox.toolSet)
        let restore = HostedDevicePreferences.saving([PencilToolbox.storageKey])
        defer { restore() }
        let leftCanvas = try await firstCanvas(of: left), rightCanvas = try await firstCanvas(of: right)
        leftToolbox.usePreset(at: 0)
        rightToolbox.usePreset(at: 0)
        leftToolbox.usePreset(at: 1)
        let pencil = leftToolbox.presetInUse.ink.inkType, pen = rightToolbox.presetInUse.ink.inkType
        XCTAssertNotEqual(pencil, pen)
        try await waitUntil("the left side's canvas takes the pencil") { (leftCanvas.tool as? PKInkingTool)?.inkType == pencil }
        XCTAssertEqual((rightCanvas.tool as? PKInkingTool)?.inkType, pen, "The right side still has its pen.")
        rightToolbox.use(.lasso)
        try await waitUntil("the right side's canvas takes the lasso") { rightCanvas.selectsInk }
        XCTAssertFalse(leftCanvas.selectsInk)
        attachScreenshot(of: window, named: "Two PDFs, the pencil on the left and the lasso on the right")
    }

    // MARK: A page that takes no line

    /// PencilKit draws nothing from the touches the test sends, as a page that stopped taking the Pencil does.
    func testAPageThatTakesNoLineOfThePencilIsPutRight() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        let (window, left, _) = try await showTwoPDFs()
        let coordinator = try XCTUnwrap(left.annotationCoordinator)
        coordinator.toolbox.usePreset(at: 0)
        let canvas = try await firstCanvas(of: left)
        try await waitUntil("the canvas has the pen") { canvas.tool is PKInkingTool }
        // Of the first page, not of the pane: on a side of an 11-inch iPad the page ends just below the pane's middle, and a
        // line beside every page rightly draws nothing.
        let middle = canvas.convert(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: window)
        for lineNumber in 1...3 {
            let start = CGPoint(x: middle.x - 60, y: middle.y + CGFloat(lineNumber) * 20)
            XCTAssertTrue(canvas.convert(canvas.bounds, to: window).contains(CGRect(x: start.x, y: start.y, width: 120, height: 1)), "Drawn on the page")
            await SynthesizedTouches(window: window, touchType: .pencil).drag(from: start, to: CGPoint(x: start.x + 120, y: start.y), steps: 10, holdSeconds: 0)
            // The monitor looks once a second.
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 1_700)
            if lineNumber == 2 {
                XCTAssertTrue(canvas.drawingGestureRecognizer.isEnabled)
                XCTAssertEqual(canvas.drawingGestureRecognizer.state, .possible, "Reset, it takes the next line.")
                XCTAssertTrue(canvas.window === window, "The view is still the one shown.")
            }
        }
        try await waitUntil("the PDF's view is built again") { canvas.window == nil }
        let newView = try XCTUnwrap(shownPDFViews(in: window).first)
        XCTAssertFalse(newView === left)
        XCTAssertEqual(newView.annotationCoordinator?.isWriting, true)
    }

    func testAPopoverLeftOverThePageIsTakenDownAfterTwoTouchesBesideIt() async throws {
        let (window, _, _) = try await showTwoPDFs()
        let popover = UIViewController()
        popover.modalPresentationStyle = .popover
        popover.preferredContentSize = CGSize(width: 200, height: 200)
        let staying = StayingPopover()
        let presentation = try XCTUnwrap(popover.popoverPresentationController)
        presentation.sourceView = window.rootViewController?.view
        presentation.sourceRect = CGRect(x: window.bounds.midX, y: 60, width: 1, height: 1)
        presentation.delegate = staying
        window.rootViewController?.present(popover, animated: false)
        try await waitUntil("the popover shows") { popover.viewIfLoaded?.window != nil && !popover.isBeingPresented }
        let beside = CGPoint(x: 60, y: window.bounds.maxY - 80)
        for _ in 1...2 {
            await SynthesizedTouches(window: window).move(paths: [(beside, beside)], steps: 1, stepSeconds: 0.03, holdSeconds: 0)
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 200)
        }
        try await waitUntil("the popover is taken down") { popover.presentingViewController == nil }
    }

    /// A popover that a touch beside it does not dismiss, as one left behind.
    private final class StayingPopover: NSObject, UIPopoverPresentationControllerDelegate {
        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool { false }
    }

    // MARK: Part of one PDF on the other

    func testALiveViewCopiedFromOnePDFIsPastedOnTheOtherAsAPicture() async throws {
        let (_, left, right) = try await showTwoPDFs()
        let leftCoordinator = try XCTUnwrap(left.annotationCoordinator), rightCoordinator = try XCTUnwrap(right.annotationCoordinator)
        let leftCanvas = try await firstCanvas(of: left), rightCanvas = try await firstCanvas(of: right)
        let place = try XCTUnwrap(PDFLinkPlace(pageNumber: 1, region: CGRect(x: 60, y: 300, width: 200, height: 100)))
        let picture = try XCTUnwrap(leftCanvas.picture(of: place))
        LassoPasteboard.copyLiveView("![[Left.pdf#\(place.fragment)]]", picture: picture)
        XCTAssertTrue(LassoPasteboard.holdsCopyMadeHere)
        XCTAssertEqual(LassoPasteboard.pasteboard.string, "![[Left.pdf#\(place.fragment)]]", "A note takes the live view itself.")
        XCTAssertFalse(LassoPasteboard.pasteboard.hasImages, "A picture there is what a note would paste instead.")
        let rightSession = rightCoordinator.session
        let page = try XCTUnwrap(rightSession.document.page(at: 0))
        rightCanvas.inkSelection.paste(at: CGPoint(x: rightCanvas.contentSize.width / 2, y: rightCanvas.contentSize.height / 2))
        try await waitUntil("the other PDF has the picture") { rightSession.pictures(on: page).count == 1 }
        XCTAssertEqual(try XCTUnwrap(rightSession.pictures(on: page).first).bounds.width / 200, 1, accuracy: 0.1, "As large as on its own page.")
        XCTAssertTrue(leftCoordinator.session.pictures(on: try XCTUnwrap(leftCoordinator.session.document.page(at: 0))).isEmpty)
    }

    func testPartOfOnePDFLetGoOverTheOtherIsPlacedThere() async throws {
        let (_, left, right) = try await showTwoPDFs()
        let leftCanvas = try await firstCanvas(of: left)
        _ = try await firstCanvas(of: right)
        let rightCoordinator = try XCTUnwrap(right.annotationCoordinator)
        let place = try XCTUnwrap(PDFLinkPlace(pageNumber: 1, region: CGRect(x: 60, y: 300, width: 200, height: 100)))
        let actions = PDFLiveViewActions(embed: { place in place.fragment }, addToNote: nil, noteName: nil)
        let dragged = DraggedPDFPlace(place: place, actions: actions, sourceView: left, picture: { leftCanvas.picture(of: place) })
        let page = try XCTUnwrap(rightCoordinator.session.document.page(at: 0))
        let target = CGPoint(x: 300, y: 400)
        let placedCount = await rightCoordinator.pictureDrops?.placePictures(ofParts: [dragged], atViewPoint: right.convert(target, from: page))
        XCTAssertEqual(placedCount, 1)
        let picture = try XCTUnwrap(rightCoordinator.session.pictures(on: page).first)
        XCTAssertEqual(picture.bounds.midX, target.x, accuracy: 2)
        XCTAssertEqual(picture.bounds.midY, target.y, accuracy: 2)
    }

    // MARK: The page number

    func testThePageNumberOfASideAsksForThePageToGoTo() async throws {
        let (window, left, right) = try await showTwoPDFs()
        try PencilBarPlacementHostedTests.setAccessibilityRuntimeEnabled(true)
        let label = "Page 1 of 4"
        var buttons: [NSObject] = []
        try await waitUntil("each side shows its page number") {
            buttons = PencilBarPlacementHostedTests.accessibilityElements(in: window).filter { element in element.accessibilityLabel == label }
            return buttons.count == 2
        }
        attachScreenshot(of: window, named: "Two PDFs with their page numbers")
        XCTAssertTrue(try XCTUnwrap(buttons.first).accessibilityActivate())
        try await waitUntil("the popover shows") { window.rootViewController?.presentedViewController != nil }
        attachScreenshot(of: window, named: "The page asked for")
        XCTAssertEqual(left.annotationCoordinator?.viewer.pageIndex, 0)
        XCTAssertEqual(right.annotationCoordinator?.viewer.pageIndex, 0)
    }

    // MARK: Colors

    /// A color found by moving a finger over the spectrum is never reported as picked; the tap outside that closes the
    /// picker lost it.
    func testAColorOnlyDraggedToInThePickerIsAddedAsItCloses() async throws {
        XCTAssertNil(SynthesizedTouches.unavailableReason)
        for label in ["Add to Favorite Colors", "Other Color"] {
            let suiteName = "PDFsSideBySide-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
            let toolbox = PencilToolbox(defaults: defaults)
            let colorsBefore = GraphitePreferences.colorPalette(decoding: nil)
            defaults.set(try JSONEncoder().encode(colorsBefore), forKey: GraphitePreferences.colorPaletteKey)
            let bar = PencilToolbar(toolbox: toolbox, drawsShapes: .constant(false), addImage: {})
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .defaultAppStorage(defaults)
            let window = try show(bar)
            try PencilBarPlacementHostedTests.setAccessibilityRuntimeEnabled(true)
            func shownElement(_ elementLabel: String) -> NSObject? {
                PencilBarPlacementHostedTests.accessibilityElements(in: window).first { element in element.accessibilityLabel == elementLabel }
            }
            try await waitUntil("\(label) shows") { shownElement(label) != nil }
            // The bar takes its form over its first layouts, and only the button of the form it ends on is pressed.
            try await SynthesizedStrokes.waitForPageToDraw(milliseconds: 500)
            XCTAssertTrue(try XCTUnwrap(shownElement(label)).accessibilityActivate())
            var picker: UIColorPickerViewController?
            try await waitUntil("the picker shows") {
                picker = window.rootViewController?.presentedViewController as? UIColorPickerViewController
                return picker != nil && picker?.isBeingPresented == false
            }
            let shownPicker = try XCTUnwrap(picker)
            let teal = UIColor(red: 0x1a / 255.0, green: 0x7f / 255.0, blue: 0x6b / 255.0, alpha: 1)
            for color in [UIColor.brown, teal] { shownPicker.delegate?.colorPickerViewController?(shownPicker, didSelect: color, continuously: true) }
            try await waitUntil("the ink takes the color") { toolbox.presetInUse.colorHex == "#1a7f6b" }
            let outside = CGPoint(x: 40, y: window.bounds.maxY - 60)
            await SynthesizedTouches(window: window).move(paths: [(outside, outside)], steps: 1, stepSeconds: 0.03, holdSeconds: 0)
            try await waitUntil("the picker closes") { window.rootViewController?.presentedViewController == nil }
            func storedHexes() -> [String] {
                GraphitePreferences.colorPalette(decoding: defaults.data(forKey: GraphitePreferences.colorPaletteKey)).map(\.hex)
            }
            try await waitUntil("\(label): the color is a swatch") { storedHexes().last == "#1a7f6b" }
            XCTAssertEqual(storedHexes().count, colorsBefore.count + 1, "\(label): one swatch, not one for each color passed over.")
            let addedColorName = try XCTUnwrap(GraphitePreferences.colorPalette(decoding: defaults.data(forKey: GraphitePreferences.colorPaletteKey)).last?.name)
            // Past the strip's end the color is there and out of view: it has to stand before the plus.
            try await waitUntil("\(label): the new swatch is in view") {
                guard let swatch = shownElement(addedColorName), let plus = shownElement("Add to Favorite Colors") else { return false }
                return swatch.accessibilityFrame.maxX <= plus.accessibilityFrame.minX + 1
            }
            attachScreenshot(of: window, named: "\(label): the color added")
        }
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

    /// A vault with two PDFs of four pages, written on side by side with the fixed bar.
    private func showTwoPDFs() async throws -> (UIWindow, left: GraphitePDFDisplayView, right: GraphitePDFDisplayView) {
        let directory = try TemporaryVault.make(prefix: "PDFsSideBySide", for: self).root
        let paper = try PDFTemplateGenerator.documentData(paper: PaperSpecification(template: .blank), pageCount: 4)
        for name in ["Left.pdf", "Right.pdf"] { try paper.write(to: directory.appendingPathComponent(name)) }
        let workspace = WorkspaceModel()
        workspace.folderAccess = FolderAccess(root: directory)
        workspace.store = VaultStore(root: directory)
        workspace.index = try VaultIndex(databaseURL: directory.appendingPathComponent("index.sqlite"))
        await workspace.open(try VaultPath("Left.pdf"))
        let leftSession = try XCTUnwrap(workspace.pdfSession)
        workspace.splitRight()
        await workspace.open(try VaultPath("Right.pdf"))
        let rightSession = try XCTUnwrap(workspace.pdfSession)
        XCTAssertFalse(leftSession === rightSession)
        for session in [leftSession, rightSession] { session.isWriting = true }
        let window = try show(GraphiteRootView(workspace: workspace))
        try await waitUntil("both PDFs show") {
            [leftSession, rightSession].allSatisfy { session in (session.pdfView as? GraphitePDFDisplayView)?.window === window }
        }
        return (window, try XCTUnwrap(leftSession.pdfView as? GraphitePDFDisplayView), try XCTUnwrap(rightSession.pdfView as? GraphitePDFDisplayView))
    }

    private func shownPDFViews(in view: UIView) -> [GraphitePDFDisplayView] {
        if let pdfView = view as? GraphitePDFDisplayView { return [pdfView] }
        return view.subviews.flatMap(shownPDFViews)
    }

    private func firstCanvas(of view: GraphitePDFDisplayView) async throws -> PDFPageCanvasView {
        let coordinator = try XCTUnwrap(view.annotationCoordinator)
        let page = try XCTUnwrap(coordinator.session.document.page(at: 0))
        try await waitUntil("the first page's canvas is written on") {
            guard let canvas = coordinator.canvasesByPage[ObjectIdentifier(page)] else { return false }
            return coordinator.isWriting && canvas.window != nil && !canvas.isRestoringStoredInk && canvas.delegate === coordinator && canvas.bounds.width > 0
        }
        return try XCTUnwrap(coordinator.canvasesByPage[ObjectIdentifier(page)])
    }

    private func attachScreenshot(of window: UIWindow, named name: String) {
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
