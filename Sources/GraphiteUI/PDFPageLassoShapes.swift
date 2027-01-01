/**
 * File: PDFPageLassoShapes.swift
 * ------------------------------
 * Layer: UI
 * Description: Page shapes as the lasso takes them on an iPad PDF page, beside its pictures and text boxes: framed, moved,
 *              resized, recoloured, copied and removed as steps of the PDF's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 01/01/2027
 */
#if canImport(UIKit)
import UIKit
import PDFKit
import GraphiteCore
import GraphiteApple

/// Page shapes as the lasso takes them (`PDFPageCanvasView: LassoCanvasContent`): each is one of the lasso's pictures, known
/// by `shapeIdentifierPrefix` and its name and framed by its annotation's rectangle, in the canvas's drawing coordinates.
/// A shape another application left without a name is not taken. None is taken in a PDF shown without changes, or while
/// another device's version of the PDF waits for the ink, as no ink is changed then either.
extension PDFPageCanvasView {
    static let shapeIdentifierPrefix = LassoSelectionKinds.shapeIdentifierPrefix
    typealias LassoShapeEntry = (identifier: String, annotation: PDFAnnotation, shape: PDFShape)

    private var sessionTakingShapeChanges: PDFSession? {
        guard let session = annotationCoordinator?.session, !session.isProtected, session.versionWaitingForInk.version == nil else { return nil }
        return session
    }

    var takesLassoShapes: Bool { page != nil && sessionTakingShapeChanges != nil }

    /// The page's shapes the lasso can take, the lowest first; the first of two of one name.
    private func lassoShapeEntries() -> [LassoShapeEntry] {
        guard let page, sessionTakingShapeChanges != nil else { return [] }
        var takenNames: Set<String> = []
        return page.annotations.compactMap { annotation in
            guard PDFShape.isShape(annotation), let name = annotation.persistentName, !name.isEmpty,
                  takenNames.insert(name).inserted, let shape = PDFShape(annotation: annotation) else { return nil }
            return (Self.shapeIdentifierPrefix + name, annotation, shape)
        }
    }

    /// The same by what the lasso calls them, read once for several.
    func lassoShapesByIdentifier() -> [String: LassoShapeEntry] {
        Dictionary(lassoShapeEntries().map { entry in (entry.identifier, entry) }, uniquingKeysWith: { lowest, _ in lowest })
    }

    private func lassoShapeEntry(identifiedAs identifier: String) -> LassoShapeEntry? {
        guard identifier.hasPrefix(Self.shapeIdentifierPrefix) else { return nil }
        return lassoShapeEntries().first { entry in entry.identifier == identifier }
    }

    func lassoShapePictures(coordinates: PageCoordinates) -> [LassoPicture] {
        lassoShapeEntries().map { entry in
            LassoPicture(identifier: entry.identifier, frame: drawingRectangle(fromPage: entry.shape.bounds, coordinates: coordinates),
                         rotationRadians: 0)
        }
    }

    /// The shape drawn as the unturned page draws it, as the lasso's frame carries it.
    func lassoShapeImage(_ identifier: String, coordinates: PageCoordinates) -> UIImage? {
        guard let entry = lassoShapeEntry(identifiedAs: identifier) else { return nil }
        let frame = drawingRectangle(fromPage: entry.shape.bounds, coordinates: coordinates)
        guard frame.width > 0, frame.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = LassoAreaCapture.pixelsPerPoint(for: frame, screenPixelsPerPoint: LassoAreaCapture.preferredPixelsPerPoint)
        let cropBox = coordinates.cropBox
        let scaleX = coordinates.overlaySize.width / max(cropBox.width, 1), scaleY = coordinates.overlaySize.height / max(cropBox.height, 1)
        return UIGraphicsImageRenderer(size: frame.size, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            context.translateBy(x: -frame.minX, y: -frame.minY)
            context.concatenate(CGAffineTransform(a: scaleX, b: 0, c: 0, d: -scaleY, tx: -cropBox.minX * scaleX, ty: cropBox.maxY * scaleY))
            if PDFUncoveredTape.draw(entry.annotation, inPageCoordinates: context) { return }
            entry.annotation.drawAsShown(inPageCoordinates: context)
        }
    }

    /// The topmost shape the lasso can take whose outline or filled inside is within `reach` of a point of the drawing.
    func lassoShape(at drawingPoint: CGPoint, reach: CGFloat) -> String? {
        guard let coordinates = pageCoordinates else { return nil }
        let pagePoint = coordinates.pdfPoint(fromOverlay: drawingPoint)
        let pageReach = reach * coordinates.cropBox.width / max(coordinates.overlaySize.width, 1)
        return lassoShapeEntries().last { entry in entry.shape.isTouchedOrFilled(at: pagePoint, reach: pageReach) }?.identifier
    }

    func moveLassoShape(_ entry: LassoShapeEntry, to frame: CGRect, coordinates: PageCoordinates) throws {
        guard let page, let session = sessionTakingShapeChanges else { return }
        let formerFrame = drawingRectangle(fromPage: entry.shape.bounds, coordinates: coordinates)
        let moved = entry.shape.placed(by: InkLasso.transform(from: formerFrame, to: frame), coordinates: coordinates)
        try session.changeShape(entry.annotation, on: page, to: moved, actionName: "Move Selection")
    }

    func deleteLassoShape(_ entry: LassoShapeEntry) throws {
        guard let page, let session = sessionTakingShapeChanges else { return }
        try session.changeShape(entry.annotation, on: page, to: nil, actionName: "Delete Selection")
    }

    func copiedLassoShapes(_ identifiers: [String]) -> [PDFCopiedShape] {
        guard let coordinates = pageCoordinates else { return [] }
        let wanted = Set(identifiers)
        return lassoShapeEntries().filter { entry in wanted.contains(entry.identifier) }.map { entry in
            PDFCopiedShape(entry.shape, opacity: PDFShapeOpacity(of: entry.annotation), coordinates: coordinates)
        }
    }

    /// Adds the shapes over everything on the page and returns their identifiers.
    func addLassoShapes(_ shapes: [PDFCopiedShape]) -> [String] {
        guard let page, let session = sessionTakingShapeChanges, let coordinates = pageCoordinates else { return [] }
        var identifiers: [String] = []
        do {
            try session.changeObjectsTogether {
                for shape in shapes.compactMap({ copied in copied.shape(coordinates: coordinates) }) {
                    try session.addShape(shape, on: page)
                    identifiers.append(Self.shapeIdentifierPrefix + shape.name)
                }
            }
        } catch {
            session.reportFailedChange(error)
        }
        return identifiers
    }

    func recolorLassoShapes(_ identifiers: [String], to color: PDFTextColor) {
        guard let page, let session = sessionTakingShapeChanges else { return }
        do {
            let shapes = lassoShapesByIdentifier()
            try session.changeObjectsTogether {
                for entry in identifiers.compactMap({ identifier in shapes[identifier] }) {
                    try session.changeShape(entry.annotation, on: page, to: entry.shape.colored(color), actionName: "Change Color")
                }
            }
        } catch {
            session.reportFailedChange(error)
        }
    }

    /// Hides the shapes the selection's frame carries, through their annotations where PDFKit draws them, and returns their
    /// names, for the view that draws those over the ink.
    func setLassoShapesHidden(_ identifiers: Set<String>) -> Set<String> {
        let names = Set(identifiers.filter { identifier in identifier.hasPrefix(Self.shapeIdentifierPrefix) }
            .map { identifier in String(identifier.dropFirst(Self.shapeIdentifierPrefix.count)) })
        guard let page else { return names }
        for annotation in page.annotations where PDFShape.isShape(annotation) && overlayView?.objectsOverInkView.draws(annotation) != true {
            guard let name = annotation.persistentName else { continue }
            let isHidden = names.contains(name)
            if annotation.shouldDisplay == isHidden { annotation.shouldDisplay = !isHidden }
        }
        return names
    }
}
#endif
