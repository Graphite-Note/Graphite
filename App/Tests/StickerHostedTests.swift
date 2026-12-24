/**
 * File: StickerHostedTests.swift
 * ------------------------------
 * Layer: Tests
 * Description: Hosted iPad tests of stickers: Save as Sticker… in the lasso's and a picture's "…" menu only with a
 *              vault's stickers, the see-through picture the lasso saves, the name asked for in a popover beside it,
 *              a sticker placed in a drawing, and one chosen in the sheet.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import XCTest
import PencilKit
import PDFKit
import SwiftUI
import GraphiteApple
import GraphiteCore
@testable import GraphiteUI

@MainActor
final class StickerHostedTests: XCTestCase {
    private var vault: TemporaryVault!
    private var preferencesName = ""

    override func setUp() async throws {
        vault = try TemporaryVault.make(prefix: "StickerHosted", for: self)
        preferencesName = "StickerHosted-\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: preferencesName)
    }

    private func makeStickers() throws -> StickerCollection {
        let preferences = StickerPreferences(defaults: try XCTUnwrap(UserDefaults(suiteName: preferencesName)))
        return StickerCollection(store: VaultStore(root: vault.root), preferences: preferences, showProblem: { _ in }) { _ in }
    }

    private func window(showing controller: UIViewController) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        addTeardownBlock { window.isHidden = true; window.rootViewController = nil }
        return window
    }

    private func horizontalStroke(y: CGFloat) -> PKStroke {
        let controlPoints = stride(from: CGFloat(100), through: 400, by: 10).enumerated().map { index, x in
            PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: TimeInterval(index) / 100, size: CGSize(width: 3, height: 3),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: controlPoints, creationDate: Date()))
    }

    private func canvasWithSelectedStroke() throws -> (canvas: InfiniteCanvasView, window: UIWindow) {
        let controller = UIViewController()
        let window = try window(showing: controller)
        let canvas = InfiniteCanvasView(frame: controller.view.bounds.insetBy(dx: 40, dy: 120))
        canvas.drawing = PKDrawing(strokes: [horizontalStroke(y: 300)])
        controller.view.addSubview(canvas)
        canvas.inkSelection.isActive = true
        canvas.inkSelection.select([0])
        return (canvas, window)
    }

    func testTheLassoOffersSaveAsStickerOnlyWithAVaultsStickers() throws {
        let (canvas, _) = try canvasWithSelectedStroke()
        XCTAssertFalse(canvas.inkSelection.selectionToolbarCommands().items.contains { item in item.title == "Save as Sticker…" })
        canvas.lassoStickers = try makeStickers()
        let item = try XCTUnwrap(canvas.inkSelection.selectionToolbarCommands().items.last)
        XCTAssertEqual(item.title, "Save as Sticker…")
        XCTAssertTrue(item.isInMoreMenu, "The bar beside the selection gets no wider.")
    }

    func testTheLassosStickerIsTheInkAloneSeeThroughAtItsSizeInTheDrawing() throws {
        let (canvas, _) = try canvasWithSelectedStroke()
        let pngData = try XCTUnwrap(canvas.inkSelection.stickerDraft()).makePNG()
        let picture = try XCTUnwrap(UIImage(data: pngData)?.cgImage)
        let measure = try XCTUnwrap(PictureNaturalSize.measure(ofImageData: pngData))
        // The stroke is 300 points long; its picture keeps 4 points clear around the ink.
        XCTAssertEqual(measure.widthInPoints, 311, accuracy: 15)
        var pixels = [UInt8](repeating: 0, count: picture.width * picture.height * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        XCTAssertEqual(pixels[3], 0, "The corner is see-through.")
        XCTAssertGreaterThan(pixels[(picture.height / 2) * picture.width * 4 + (picture.width / 2) * 4 + 3], 200, "The middle of the stroke is ink.")
    }

    func testTheNameIsAskedForInAPopoverBesideTheSelection() async throws {
        let (canvas, window) = try canvasWithSelectedStroke()
        canvas.lassoStickers = try makeStickers()
        try XCTUnwrap(canvas.inkSelection.selectionToolbarCommands().items.last).action()
        try await waitUntil("the popover opens") { window.rootViewController?.presentedViewController is StickerNamePopover }
        let popover = try XCTUnwrap(window.rootViewController?.presentedViewController)
        XCTAssertEqual(popover.modalPresentationStyle, .popover)
        XCTAssertNotNil(popover.popoverPresentationController?.sourceView, "It points at the selection.")
        try await waitUntil("the popover is as large as its form") { popover.preferredContentSize.height > 0 }
        XCTAssertLessThan(popover.preferredContentSize.height, 200)
        XCTAssertTrue(canvas.inkSelection.hasSelection, "Asking for the name leaves the selection.")
        popover.dismiss(animated: false)
        try await waitUntil("the popover is gone") { window.rootViewController?.presentedViewController == nil }
        XCTAssertFalse(FileManager.default.fileExists(atPath: vault.root.appendingPathComponent("Stickers").path), "Closing it saves nothing.")
    }

    func testAStickerIsPlacedInADrawingAtTheSizeItWasSavedAt() async throws {
        let (canvas, _) = try canvasWithSelectedStroke()
        let draft = try XCTUnwrap(canvas.inkSelection.stickerDraft())
        let stickers = try makeStickers()
        let sticker = try await stickers.save(named: "Underline", makePNG: draft.makePNG)
        let controller = DrawingCanvasController(hasChanges: false, pictures: [], paper: .plain, background: .white)
        controller.canvasWidth = 1_000
        await controller.placePicture(fromFileAt: try XCTUnwrap(stickers.location(of: sticker)))
        XCTAssertNil(controller.pictureErrorMessage)
        XCTAssertEqual(try XCTUnwrap(controller.pictures.first).picture.frame.width, 311, accuracy: 15)
    }

    func testAPicturesBarOffersSaveAsStickerOnceTheVaultsStickersAreThere() async throws {
        let location = vault.root.appendingPathComponent("Worksheet.pdf")
        var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 600)
        let context = try XCTUnwrap(CGContext(location as CFURL, mediaBox: &mediaBox, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        let session = try await PDFSession.open(location)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 50)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        }
        try await session.addPicture(imageData: try XCTUnwrap(picture.pngData()), placement: (pageIndex: 0, center: CGPoint(x: 200, y: 300)))
        let input = PDFAnnotationInput(isEnabled: true, drawsWithFinger: false, showsToolPicker: false)
        let view = GraphitePDFView(session: session, input: input).environment(\.stickers, try makeStickers())
        let window = try window(showing: UIHostingController(rootView: view))
        try await waitUntil("the PDF shows") { (session.pdfView as? GraphitePDFDisplayView)?.window === window }
        let toolbar = try XCTUnwrap((session.pdfView as? GraphitePDFDisplayView)?.annotationCoordinator?.pictureSelectionController?.toolbar)
        try await waitUntil("the stickers reach the picture's bar") { toolbar.stickers != nil }
        XCTAssertEqual(toolbar.items().filter(\.isInMoreMenu).map(\.title), ["Bring Image Forward", "Send Image Backward", "Save as Sticker…"])
    }
}

/// The sheet of stickers, its tiles pressed as an assistive technology presses them.
@MainActor
final class StickerSheetHostedTests: SettingsHostedTestCase {
    private struct SheetOverDrawing: View {
        let stickers: StickerCollection
        let place: (URL) -> Void
        @State private var isPresented = true

        var body: some View {
            Color.clear.modifier(StickerPicking(isPresented: $isPresented, place: place)).environment(\.stickers, stickers)
        }
    }

    func testAStickerChosenInTheSheetIsPlacedAndOfferedFirstTheNextTime() async throws {
        let vault = try TemporaryVault.make(prefix: "StickerSheet", for: self)
        let preferences = StickerPreferences(defaults: device.defaults)
        let stickers = StickerCollection(store: VaultStore(root: vault.root), preferences: preferences, showProblem: { _ in }) { _ in }
        for (name, color) in [("Star", UIColor.systemYellow), ("Arrow", .systemRed)] {
            let picture = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 30)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 60, height: 30))
            }
            let pngData = try XCTUnwrap(picture.pngData())
            try await stickers.save(named: name) { pngData }
        }
        let offeredBefore = try await stickers.stickers()
        XCTAssertEqual(offeredBefore.map(\.stem), ["Arrow", "Star"])

        let drawing = DrawingCanvasController(hasChanges: false, pictures: [], paper: .plain, background: .white)
        drawing.canvasWidth = 1_000
        let controller = try host(SheetOverDrawing(stickers: stickers) { location in Task { await drawing.placePicture(fromFileAt: location) } })
        let tile = try await element(in: controller, "the Star tile") { object in object.accessibilityLabel == "Star" }
        XCTAssertTrue(tile.accessibilityTraits.contains(.button))
        XCTAssertTrue(tile.accessibilityActivate(), "VoiceOver can press the tile.")
        try await waitUntil("the sticker is in the drawing") { !drawing.pictures.isEmpty }
        XCTAssertNil(drawing.pictureErrorMessage)
        try await waitUntil("the sheet closes") { controller.presentedViewController == nil }
        let offeredAfter = try await stickers.stickers()
        XCTAssertEqual(offeredAfter.map(\.stem), ["Star", "Arrow"])
    }
}
#endif
