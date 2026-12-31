/**
 * File: LassoTools.swift
 * ----------------------
 * Layer: UI
 * Description: The lasso's shape and the laser pointer's look as kept on the device, where the lasso's pictures go,
 *              what a canvas gives the lasso besides its ink (`LassoCanvasContent`), pictures of a lassoed area, and
 *              what can be pasted on a page or a drawing.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 31/12/2026
 */

import Foundation
import CoreGraphics
import SwiftUI
import GraphiteCore
import GraphiteApple

/// How Graphite's lasso is drawn: a loop drawn freehand around what to take, or a box
/// dragged from one corner to the opposite one. Chosen from the lasso's button and kept
/// between launches, for every canvas.
enum LassoShape: String, CaseIterable, Identifiable {
    case freehand, rectangle

    static let preferenceKey = "GraphiteLassoShape"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .freehand: "Freehand"
        case .rectangle: "Rectangle"
        }
    }
    var symbolName: String {
        switch self {
        case .freehand: "lasso"
        case .rectangle: "rectangle.dashed"
        }
    }

    /// The shape kept in `defaults`; freehand when none, or one this build does not know, is kept.
    static func stored(in defaults: UserDefaults) -> LassoShape {
        defaults.string(forKey: preferenceKey).flatMap(LassoShape.init(rawValue:)) ?? .freehand
    }

    func store(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.preferenceKey)
    }

    /// The shape kept on this device, for the Pencil tools made outside the workspace.
    static var stored: LassoShape {
        get { stored(in: .standard) }
        set { newValue.store(in: .standard) }
    }
}

/// What the laser pointer shows: a glowing dot under the Pencil or finger that is gone
/// when it lifts, or a line that stays while it is drawn and fades once it lifts. Kept between launches.
enum LaserPointerStyle: String, CaseIterable, Identifiable {
    case dot, line

    static let preferenceKey = "GraphiteLaserPointerStyle"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .dot: "Dot"
        case .line: "Line"
        }
    }
    var symbolName: String {
        switch self {
        case .dot: "circle.fill"
        case .line: "scribble"
        }
    }

    /// The style kept in `defaults`; the dot when none, or one this build does not know, is kept.
    static func stored(in defaults: UserDefaults) -> LaserPointerStyle {
        defaults.string(forKey: preferenceKey).flatMap(LaserPointerStyle.init(rawValue:)) ?? .dot
    }

    func store(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.preferenceKey)
    }

    /// The style kept on this device, for the Pencil tools made outside the workspace.
    static var stored: LaserPointerStyle {
        get { stored(in: .standard) }
        set { newValue.store(in: .standard) }
    }
}

/// Where a picture of the page, taken with the lasso, can be inserted as an attachment:
/// the note a PDF is embedded in, the note open beside a PDF, or the note a drawing
/// belongs to.
struct LassoNoteDestination {
    /// The note's name, for "Add to “Name”".
    let noteName: String
    /// Saves PNG data as an attachment of the note, under a name made from the second
    /// argument (such as "Lecture 3, page 4"), and embeds it there.
    let addImage: (_ pngData: Data, _ name: String) -> Void
}

extension WorkspaceModel {
    /// Saves a picture taken with the lasso as an attachment of the note, where the note's
    /// attachments go, and embeds it as a pasted image is: at the cursor once the person
    /// has placed it, else at the end, so pictures collect in the order they were taken,
    /// as quotes from a PDF do.
    func addLassoPicture(_ pngData: Data, named name: String, to note: MarkdownSession) async {
        let endOfNote = NSRange(location: (note.text as NSString).length, length: 0)
        await saveAttachment(pngData, stem: LassoNoteDestination.fileStem(for: name), fileExtension: "png", into: note,
                             at: note.hasPlacedCursor ? nil : endOfNote)
    }
}

#if canImport(UIKit)
extension WorkspaceModel {
    /// The note a drawing goes into, or was opened over an image from, while that note is
    /// open: where the lasso's pictures of the drawing can be added.
    func lassoNoteDestination(for request: DrawingEditorRequest) -> LassoNoteDestination? {
        let notePath: VaultPath?
        switch request.target {
        case .newDrawing(let path, _): notePath = path
        case .drawingOnImage(_, let path): notePath = path
        case .existingDrawing: notePath = nil
        }
        guard let notePath, let note = openMarkdownSession(at: notePath) else { return nil }
        return .note(note, in: self)
    }
}
#endif

extension LassoNoteDestination {
    /// The note a view shows, as the destination of the lasso's pictures in it.
    @MainActor static func note(_ note: MarkdownSession, in workspace: WorkspaceModel) -> LassoNoteDestination {
        LassoNoteDestination(noteName: workspace.preferences.displayName(for: note.path)) { pngData, name in
            Task { await workspace.addLassoPicture(pngData, named: name, to: note) }
        }
    }

    /// A file name from a picture's name: characters that a file name or a link cannot hold
    /// become hyphens, and an empty name becomes "Screenshot".
    static func fileStem(for name: String) -> String {
        let reservedCharacters = CharacterSet(charactersIn: "/\\:*?\"<>|#^[]")
        let stem = name.unicodeScalars.map { scalar in reservedCharacters.contains(scalar) ? "-" : String(scalar) }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return stem.isEmpty ? "Screenshot" : stem
    }
}

extension EnvironmentValues {
    /// The note a view's embedded PDFs belong to, for the lasso's Add to Note.
    @Entry var lassoNoteDestination: LassoNoteDestination? = nil
}

#if canImport(UIKit)
import UIKit
import PencilKit
import LinkPresentation
import ImageIO
import UniformTypeIdentifiers

/// The colors of what the lasso draws over a page. The pages and a drawing's paper keep
/// their own colors in dark appearance, so these do not follow the appearance: the accent
/// of the window's vault as it reads on white, over a white halo that keeps it visible on dark ink and pictures.
@MainActor
enum LassoColors {
    static func line(for traitCollection: UITraitCollection) -> UIColor {
        let pageTraits = traitCollection.modifyingTraits { traits in traits.userInterfaceStyle = .light }
        let accent = PlatformColor.graphiteAccent(hex: traitCollection[WindowAccentTrait.self] ?? GraphitePreferences.storedAccentHex()) ?? .systemBlue
        return accent.resolvedColor(with: pageTraits)
    }

    static let halo = UIColor.white.withAlphaComponent(0.9)
    /// The enclosed area is tinted this faintly, so it reads as an area and not as ink.
    static let areaFillOpacity: CGFloat = 0.08
}

/// A picture placed on a page or a drawing, as Graphite's lasso sees it: in the drawing's
/// coordinates, whose top-left corner is the page's or the drawing's.
struct LassoPicture: Equatable {
    /// Unique among the canvas's pictures.
    let identifier: String
    /// The picture's frame before it is turned.
    var frame: CGRect
    /// How far the picture is turned about its middle, in radians, clockwise on screen.
    var rotationRadians: Double

    /// The upright rectangle the picture covers once turned.
    var boundingFrame: CGRect { PictureRotation.boundingRectangle(of: frame, turnedBy: rotationRadians) }

    /// The picture's four corners as turned, which a loop must mostly enclose to take it.
    var corners: [CGPoint] {
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        return [CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY)].map { corner in
            PictureRotation.point(corner, turnedBy: rotationRadians, about: middle)
        }
    }
}

/// What a canvas offers Graphite's lasso besides its ink: the pictures placed under the
/// ink, which a selection moves, resizes and deletes with the ink; and what lies under
/// the ink, for a picture of an area. PDF pages and the drawing editor's canvas provide it.
@MainActor
protocol LassoCanvasContent: AnyObject {
    /// The pictures under the ink, the lowest first.
    func lassoPictures() -> [LassoPicture]
    /// Whether text boxes go here, and the lasso's panel has a switch for them.
    var offersTextBoxesToLasso: Bool { get }
    /// The picture's image as it is drawn, upright.
    func lassoPictureImage(_ identifier: String) -> UIImage?
    /// Moves or resizes pictures to new frames, each kept turned as it was. Called in the
    /// same turn of the run loop as the ink's change, so both are one step of the history.
    func moveLassoPictures(to frames: [String: CGRect])
    /// Removes pictures, in the same step of the history as the ink removed with them.
    func deleteLassoPictures(_ identifiers: [String])
    /// Hides pictures while the selection's frame carries their picture.
    func setLassoPicturesHidden(_ identifiers: Set<String>)
    /// Draws what lies under the ink in a region of the drawing's coordinates: the PDF
    /// page with its pictures, or a drawing's paper and pictures. The context's coordinates
    /// are the drawing's.
    func drawContentUnderInk(in context: CGContext, region: CGRect)
    /// How many quarter turns clockwise the drawing is shown at, as a turned PDF page is.
    var lassoDisplayQuarterTurns: Int { get }
    /// The part of the drawing's coordinates there is anything in, which a picture of an
    /// area is kept to: the page, or the width of a drawing.
    var lassoDrawingBounds: CGRect { get }
    /// A name for a picture taken of an area, such as "Lecture 3, page 4".
    var lassoCaptureName: String { get }
    /// Where such a picture can be added as an attachment; nil when there is no note.
    var lassoNoteDestination: LassoNoteDestination? { get }
    /// The menu item that gives a note a live view of a region of the drawing: the part of a PDF's page, as it is whenever
    /// the note is read. Nil where there is no page or no note to link from; such an area is not dragged out either.
    func lassoLiveViewElement(of region: CGRect) -> UIAction?
    /// The vault's stickers, for Save as Sticker…; nil where no vault is open.
    var lassoStickers: StickerCollection? { get }
    /// Places an image as a picture with its middle at a point of the drawing, at its own
    /// size where that fits, selected to be arranged, as one step of the history.
    func pastePicture(_ imageData: Data, centeredAt drawingPoint: CGPoint)
    /// Brings the selected pictures forward or sends them back among the page's objects
    /// together, keeping their order among themselves, as one step of the history.
    func arrangeLassoPictures(_ identifiers: [String], _ arrangement: PDFArrangement)
    /// The arrangements that would move some of the selected pictures, for dimming the others;
    /// none where the pictures have no stacking order of their own.
    func possibleLassoPictureArrangements(_ identifiers: [String]) -> Set<PDFArrangement>
    /// Whether page shapes can be added here: a PDF page that takes changes. A page's shapes are among its pictures.
    var takesLassoShapes: Bool { get }
    /// The topmost page shape whose outline or filled inside is within `reach` of a point of the drawing.
    func lassoShape(at drawingPoint: CGPoint, reach: CGFloat) -> String?
    /// The page shapes among the identifiers, as they are copied, in the drawing's coordinates.
    func copiedLassoShapes(_ identifiers: [String]) -> [PDFCopiedShape]
    /// Adds page shapes as steps of the history and returns their identifiers.
    func addLassoShapes(_ shapes: [PDFCopiedShape]) -> [String]
    /// Gives the page shapes among the identifiers a colour.
    func recolorLassoShapes(_ identifiers: [String], to color: PDFTextColor)
}

/// A drawing has no text boxes and no page shapes, and its pictures have no stacking order to change: only a PDF page
/// has these. A canvas outside a vault has no stickers.
extension LassoCanvasContent {
    func lassoLiveViewElement(of region: CGRect) -> UIAction? { nil }
    var lassoStickers: StickerCollection? { nil }
    var offersTextBoxesToLasso: Bool { false }

    func arrangeLassoPictures(_ identifiers: [String], _ arrangement: PDFArrangement) {}

    func possibleLassoPictureArrangements(_ identifiers: [String]) -> Set<PDFArrangement> { [] }

    var takesLassoShapes: Bool { false }
    func lassoShape(at drawingPoint: CGPoint, reach: CGFloat) -> String? { nil }
    func copiedLassoShapes(_ identifiers: [String]) -> [PDFCopiedShape] { [] }
    func addLassoShapes(_ shapes: [PDFCopiedShape]) -> [String] { [] }
    func recolorLassoShapes(_ identifiers: [String], to color: PDFTextColor) {}
}

/// Pictures of an area of a page or a drawing, taken with the lasso: the page's own
/// content, its pictures and the ink, drawn afresh at print resolution rather than taken
/// from the screen, so an area of a zoomed-out page is as sharp as the page itself.
@MainActor
enum LassoAreaCapture {
    /// Pixels per point of the drawing: 288 per inch on a PDF page, enough for print.
    nonisolated static let preferredPixelsPerPoint: CGFloat = 4
    /// The longest side of a picture, in pixels; a larger area is drawn at a lower scale.
    nonisolated static let maximumSidePixels: CGFloat = 6_000
    /// The most pixels in a picture: 24 megapixels, under 100 MB while it is drawn.
    nonisolated static let maximumPixelCount: CGFloat = 24_000_000

    /// The scale an area is drawn at: the preferred one, or what the screen shows when that
    /// is finer, kept under the limits.
    nonisolated static func pixelsPerPoint(for region: CGRect, screenPixelsPerPoint: CGFloat) -> CGFloat {
        guard region.width > 0, region.height > 0 else { return 1 }
        let wanted = max(preferredPixelsPerPoint, screenPixelsPerPoint)
        let sideLimit = maximumSidePixels / max(region.width, region.height)
        let countLimit = (maximumPixelCount / (region.width * region.height)).squareRoot()
        return max(min(wanted, sideLimit, countLimit), 0.25)
    }

    /// The picture of a region of a canvas's drawing: what lies under the ink, then the ink,
    /// turned as the page is shown. Nil for an empty region.
    static func image(of region: CGRect, drawing: PKDrawing, content: LassoCanvasContent?, screenPixelsPerPoint: CGFloat) -> UIImage? {
        let region = region.integral
        guard !region.isNull, !region.isInfinite, region.width >= 1, region.height >= 1 else { return nil }
        let scale = pixelsPerPoint(for: region, screenPixelsPerPoint: screenPixelsPerPoint)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        // Ink is drawn as it looks on white paper, as the canvases show it.
        format.preferredRange = .standard
        let strokesInRegion = drawing.strokes.filter { stroke in stroke.renderBounds.intersects(region) }
        var inkImage: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            if !strokesInRegion.isEmpty { inkImage = PKDrawing(strokes: strokesInRegion).image(from: region, scale: scale) }
        }
        let upright = UIGraphicsImageRenderer(size: region.size, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            context.saveGState()
            context.translateBy(x: -region.minX, y: -region.minY)
            content?.drawContentUnderInk(in: context, region: region)
            context.restoreGState()
            inkImage?.draw(in: CGRect(origin: .zero, size: region.size))
        }
        return turned(upright, quarterTurnsClockwise: content?.lassoDisplayQuarterTurns ?? 0)
    }

    /// The picture of ink alone, as `image(of:drawing:content:screenPixelsPerPoint:)` draws it, away from the main thread.
    nonisolated static func inkImage(of region: CGRect, drawing: PKDrawing, quarterTurnsClockwise: Int, screenPixelsPerPoint: CGFloat) -> UIImage? {
        let region = region.integral
        guard !region.isNull, !region.isInfinite, region.width >= 1, region.height >= 1 else { return nil }
        let scale = pixelsPerPoint(for: region, screenPixelsPerPoint: screenPixelsPerPoint)
        var inkImage: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { inkImage = drawing.image(from: region, scale: scale) }
        return inkImage.map { image in turned(image, quarterTurnsClockwise: quarterTurnsClockwise) }
    }

    /// The image turned clockwise by quarter turns, drawn afresh so PNG data keeps the turn.
    nonisolated static func turned(_ image: UIImage, quarterTurnsClockwise: Int) -> UIImage {
        let turns = ((quarterTurnsClockwise % 4) + 4) % 4
        guard turns != 0 else { return image }
        let size = turns % 2 == 1 ? CGSize(width: image.size.height, height: image.size.width) : image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: CGFloat(turns) * .pi / 2)
            image.draw(in: CGRect(x: -image.size.width / 2, y: -image.size.height / 2, width: image.size.width, height: image.size.height))
        }
    }

    /// Draws a picture into its frame, turned about the frame's middle.
    static func draw(_ picture: UIImage, in frame: CGRect, turnedBy rotationRadians: Double, context: CGContext) {
        context.saveGState()
        context.translateBy(x: frame.midX, y: frame.midY)
        context.rotate(by: CGFloat(rotationRadians))
        picture.draw(in: CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height))
        context.restoreGState()
    }

    /// Copies the picture of an area, as Goodnotes' screenshot does, and offers it in the
    /// system's share sheet, whose Save Image and sharing need nothing of Graphite's, with Add
    /// to Note first when there is a note. The share sheet alone left the pasteboard as it was
    /// unless its Copy was chosen, so Paste after Take Screenshot pasted nothing, or what was
    /// copied before (reported 2026-12-13, #410).
    static func presentShareSheet(for image: UIImage, name: String, destination: LassoNoteDestination?, from sourceView: UIView, sourceRect: CGRect) {
        LassoPasteboard.copyScreenshot(image)
        guard let presenter = topmostViewController(from: sourceView) else { return }
        let item = LassoCaptureItem(image: image, name: name)
        let activities = destination.map { destination in [AddToNoteActivity(destination: destination, image: image, name: name)] } ?? []
        let shareSheet = UIActivityViewController(activityItems: [item], applicationActivities: activities)
        shareSheet.popoverPresentationController?.sourceView = sourceView
        shareSheet.popoverPresentationController?.sourceRect = sourceRect
        presenter.present(shareSheet, animated: !GraphiteMotion.isReduced)
    }

    /// The screen on top in the view's window, which presents what is opened from the view.
    static func topmostViewController(from view: UIView) -> UIViewController? {
        var controller = view.window?.rootViewController
        while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
        return controller
    }
}

/// What can be pasted on a page or a drawing: ink copied with the lasso, which is pasted as
/// ink, or else an image, from Take Screenshot, a copied selection with pictures, or another
/// app, which is pasted as a picture (`PDFPicture` or a drawing's picture), movable and
/// rotatable, in one step of the history.
@MainActor
enum LassoPasteboard {
    enum Content {
        case ink([PKStroke])
        case image(Data)
    }

    /// The pasteboard pasted from: the system's, or a private one in tests, as the simulator
    /// replaces the system's with the Mac's at any moment.
    static var pasteboard: UIPasteboard = .general

    /// Whether there is anything to paste, asked without reading the pasteboard, so asking
    /// shows no paste prompt.
    static var hasContent: Bool { hasInk || hasPicture }

    static var hasPicture: Bool { pasteboard.hasImages || pasteboard.contains(pasteboardTypes: [liveViewPictureTypeIdentifier]) }

    /// Beside what Graphite copied, so a page can tell it from what another app copied.
    private static let copiedHereTypeIdentifier = "app.graphite.copied-here"

    /// Whether the pasteboard holds something copied here, which a finger's tap on a page offers to paste (`PasteOffers`).
    static var holdsCopyMadeHere: Bool { pasteboard.contains(pasteboardTypes: [copiedHereTypeIdentifier]) && hasContent }

    /// Puts one copied thing on the pasteboard, by its types, in place of what was there.
    static func copy(_ representations: [String: Data]) {
        pasteboard.items = [representations.merging([copiedHereTypeIdentifier: Data([1])]) { copied, _ in copied }]
    }

    /// The picture of a copied live view, as a PNG only a page or a drawing here looks for: beside a picture of a type
    /// every app knows, a note pasted the picture in place of the live view.
    private static let liveViewPictureTypeIdentifier = "app.graphite.live-view-picture"

    /// Puts a live view of a part of a PDF on the pasteboard: the text a note shows it by, and its picture as it is now,
    /// for a page or a drawing.
    static func copyLiveView(_ embed: String, picture: UIImage?) {
        var item = [UTType.utf8PlainText.identifier: Data(embed.utf8)]
        if let picture, let pictureData = picture.pngData() {
            item[liveViewPictureTypeIdentifier] = pictureData
            rememberScreenshot(picture)
        }
        copy(item)
    }

    static var hasInk: Bool { pasteboard.contains(pasteboardTypes: [PKAppleDrawingTypeIdentifier as String]) }

    /// Beside ink copied in Graphite, which of its strokes are monoline (`StrokeIndexBitmap`): PencilKit's archive of the
    /// drawing gives them back as pen ink (`PencilDrawingArchive`).
    private static let monolineStrokesTypeIdentifier = "app.graphite.monoline-strokes"

    /// Copied ink as the pasteboard holds it: PencilKit's drawing, which Notes and other PencilKit canvases paste as
    /// ink, and which of its strokes are monoline.
    static func inkRepresentations(of drawing: PKDrawing) -> [String: Data] {
        var representations = [PKAppleDrawingTypeIdentifier as String: drawing.dataRepresentation()]
        let monolineStrokeIndexes = PencilDrawingArchive.monolineStrokeIndexes(of: drawing)
        if !monolineStrokeIndexes.isEmpty { representations[monolineStrokesTypeIdentifier] = StrokeIndexBitmap.bitmap(of: monolineStrokeIndexes) }
        return representations
    }

    /// The pasteboard's ink, or else its image's own bytes (PNG, JPEG or HEIC as copied), or
    /// an image encoded as PNG.
    static func content(of pasteboard: UIPasteboard = LassoPasteboard.pasteboard, ignoringInk: Bool = false) -> Content? {
        if !ignoringInk, let drawingData = pasteboard.data(forPasteboardType: PKAppleDrawingTypeIdentifier as String),
           let drawing = try? PKDrawing(data: drawingData), !drawing.strokes.isEmpty {
            // Ink copied in another app comes without the list: its strokes are as PencilKit reads them.
            let monolineStrokeIndexes = pasteboard.data(forPasteboardType: monolineStrokesTypeIdentifier).map(StrokeIndexBitmap.strokeIndexes(in:)) ?? []
            return .ink(PencilDrawingArchive.drawing(drawing, withMonolineInkAt: monolineStrokeIndexes).strokes)
        }
        for typeIdentifier in [UTType.png, .jpeg, .heic].map(\.identifier) + [liveViewPictureTypeIdentifier] {
            if let imageData = pasteboard.data(forPasteboardType: typeIdentifier), !imageData.isEmpty { return .image(imageData) }
        }
        return pasteboard.image?.pngData().map(Content.image)
    }

    /// Screenshots taken here recently, by their pixel size, with their size in points: an
    /// image on the pasteboard carries no size of its own, and one taken at 4 pixels per
    /// point would otherwise be pasted at twice its size.
    private static var recentScreenshotSizes: [(pixels: CGSize, points: CGSize)] = []
    private static let rememberedScreenshotCount = 8

    /// Puts a screenshot on the pasteboard as a PNG, in place of what was there, so it is pasted
    /// as a picture on a page, in a drawing and in a note, at the size of its area. The PNG is made
    /// away from the main thread, while the share sheet comes up.
    static func copyScreenshot(_ image: UIImage) {
        copyPicture(besides: [:]) { image }
    }

    /// Copies ink at once, so it can be pasted here right away, and adds its picture for other apps once that is made.
    /// - Returns: The work on the picture, which a test waits for.
    @discardableResult
    static func copy(_ inkRepresentations: [String: Data], thenPicture makePicture: @escaping @Sendable () -> UIImage?) -> Task<Void, Never> {
        copy(inkRepresentations)
        return copyPicture(besides: inkRepresentations, makePicture)
    }

    /// Makes a picture and its PNG away from the main thread and copies it with `representations`, unless something else
    /// was copied meanwhile. The app goes on until then when it is left at once, so the app gone to has the picture to paste.
    @discardableResult
    private static func copyPicture(besides representations: [String: Data], _ makePicture: @escaping @Sendable () -> UIImage?) -> Task<Void, Never> {
        let pasteboard = pasteboard, changeCount = pasteboard.changeCount
        let backgroundTask = BackgroundTaskAssertion(name: "Make a copied picture")
        return Task {
            defer { backgroundTask.end() }
            let made = await Task.detached(priority: .userInitiated) { () -> (picture: UIImage, pngData: Data)? in
                guard let picture = makePicture(), let pngData = picture.pngData() else { return nil }
                return (picture, pngData)
            }.value
            guard let made, pasteboard === self.pasteboard, pasteboard.changeCount == changeCount else { return }
            rememberScreenshot(made.picture)
            copy(representations.merging([UTType.png.identifier: made.pngData]) { copied, _ in copied })
        }
    }

    static func rememberScreenshot(_ image: UIImage) {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        recentScreenshotSizes.append((pixels, image.size))
        if recentScreenshotSizes.count > rememberedScreenshotCount { recentScreenshotSizes.removeFirst() }
    }

    /// The width, in points, an image is pasted at before it is kept to the space there is:
    /// a screenshot taken here at the size of its area; an image with a stated resolution at
    /// that size on paper; any other at half its pixels, as on a Retina screen.
    static func preferredWidth(ofImageData imageData: Data) -> CGFloat? {
        guard let measure = PictureNaturalSize.measure(ofImageData: imageData) else { return nil }
        if let screenshot = recentScreenshotSizes.last(where: { remembered in
            abs(remembered.pixels.width - measure.shownPixelSize.width) < 1 && abs(remembered.pixels.height - measure.shownPixelSize.height) < 1
        }) {
            return screenshot.points.width
        }
        return measure.widthInPoints
    }
}

/// The picture in the share sheet, with its name as the sheet's title.
private final class LassoCaptureItem: NSObject, UIActivityItemSource {
    let image: UIImage
    let name: String

    init(image: UIImage, name: String) {
        self.image = image
        self.name = name
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any { image }
    func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { image }
    func activityViewController(_ activityViewController: UIActivityViewController, subjectForActivityType activityType: UIActivity.ActivityType?) -> String { name }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = name
        metadata.imageProvider = NSItemProvider(object: image)
        return metadata
    }
}

/// "Add to “Note”" in the share sheet: saves the picture as an attachment of the note and
/// embeds it, as pasting an image into the note does.
final class AddToNoteActivity: UIActivity {
    private let destination: LassoNoteDestination
    private let image: UIImage
    private let name: String

    init(destination: LassoNoteDestination, image: UIImage, name: String) {
        self.destination = destination
        self.image = image
        self.name = name
        super.init()
    }

    override class var activityCategory: UIActivity.Category { .action }
    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("com.graphite.study.addToNote") }
    override var activityTitle: String? { "Add to “\(destination.noteName)”" }
    override var activityImage: UIImage? { UIImage(systemName: "note.text.badge.plus") }
    override func canPerform(withActivityItems activityItems: [Any]) -> Bool { true }

    override func perform() {
        if let pngData = image.pngData() { destination.addImage(pngData, name) }
        activityDidFinish(true)
    }
}
#endif
