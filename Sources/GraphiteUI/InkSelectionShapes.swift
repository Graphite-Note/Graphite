/**
 * File: InkSelectionShapes.swift
 * ------------------------------
 * Layer: UI
 * Description: What the lasso's selection does with a PDF page's shapes beyond what it does with every picture: a tap on
 *              one selects it, they take the ink's colours, and they are duplicated and pasted as shapes.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */
#if canImport(UIKit)
import UIKit
import PencilKit
import GraphiteCore
import GraphiteApple

extension InkSelectionController {
    var selectedShapeIdentifiers: [String] {
        selectedPictureIdentifiers.filter { identifier in identifier.hasPrefix(LassoSelectionKinds.shapeIdentifierPrefix) }
    }

    /// Whether images or text boxes are selected, which are copied as a picture only.
    var hasSelectedImages: Bool { selectedPictureIdentifiers.count > selectedShapeIdentifiers.count }

    /// Selects the page shape a tap near its outline, or in its filled inside, is on; false when there is none or the
    /// Lasso panel has Handwriting off. A stroke held into a shape on a page is one, and was tapped like any stroke.
    func selectShape(at point: CGPoint) -> Bool {
        guard includedKinds.contains(.handwriting),
              let identifier = content?.lassoShape(at: drawingPoint(fromCanvas: point), reach: tapReachInDrawing) else { return false }
        select([], pictures: [identifier])
        return true
    }

    /// Gives the selected strokes and page shapes a colour, as one step of the history.
    func recolorSelection(_ color: UIColor) {
        let shapeIdentifiers = selectedShapeIdentifiers
        recolorStrokes(color)
        guard !shapeIdentifiers.isEmpty else { return }
        let components = PencilStrokeSampler.color(ofInkColored: color)
        content?.recolorLassoShapes(shapeIdentifiers, to: PDFTextColor(red: components.red, green: components.green, blue: components.blue))
        refreshSelectionFrame()
    }

    /// The colour of the first selected stroke, or else of the first selected shape.
    var selectionColor: UIColor? {
        if let stroke = selectedStrokes.first { return stroke.ink.color }
        guard let shape = content?.copiedLassoShapes(selectedShapeIdentifiers).first else { return nil }
        return UIColor(red: shape.borderColor.red, green: shape.borderColor.green, blue: shape.borderColor.blue, alpha: 1)
    }

    /// Pastes ink, and the page shapes copied with it, with their middle at a point of the canvas, and selects them. Where
    /// there are no page shapes, the strokes that draw the shapes are pasted with the ink.
    func pasteInk(_ strokes: [PKStroke], at point: CGPoint) {
        let shapeSelection = content?.takesLassoShapes == true ? LassoPasteboard.shapeSelection() : nil
        let inkStrokes = shapeSelection.map { selection in Array(strokes.prefix(max(selection.inkStrokeCount, 0))) } ?? strokes
        let shapes = shapeSelection?.shapes ?? []
        let inkBounds = inkStrokes.reduce(CGRect.null) { bounds, stroke in bounds.union(stroke.renderBounds) }
        let bounds = shapes.reduce(inkBounds) { bounds, shape in bounds.union(shape.drawingBounds) }
        guard !bounds.isNull else { return }
        let middle = drawingPoint(fromCanvas: point)
        add(inkStrokes, shapes: shapes, movedBy: CGAffineTransform(translationX: middle.x - bounds.midX, y: middle.y - bounds.midY))
    }
}
#endif
