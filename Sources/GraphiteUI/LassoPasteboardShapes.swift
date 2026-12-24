/**
 * File: LassoPasteboardShapes.swift
 * ---------------------------------
 * Layer: UI
 * Description: Page shapes copied with the lasso: kept on the pasteboard as shapes for a PDF page, and as ink strokes in
 *              the copied drawing for everything else.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */
#if canImport(UIKit)
import UIKit
import PencilKit
import GraphiteApple

extension LassoPasteboard {
    /// The shapes copied beside ink: the copied drawing's first `inkStrokeCount` strokes are the ink, and those after them
    /// draw the shapes, for what holds none.
    struct ShapeSelection: Codable, Equatable {
        var inkStrokeCount: Int
        var shapes: [PDFCopiedShape]
    }

    private static let shapesTypeIdentifier = "app.graphite.page-shapes"
    /// Keeps the strokes made of one copy's shapes apart by their dates, by which strokes are told apart.
    private static let strokeDateStep: TimeInterval = 0.001

    /// Copied ink and page shapes as the pasteboard holds them.
    static func representations(of drawing: PKDrawing, shapes: [PDFCopiedShape], copiedAt date: Date = Date()) -> [String: Data] {
        guard !shapes.isEmpty else { return inkRepresentations(of: drawing) }
        let shapeStrokes = shapes.enumerated().compactMap { index, shape in
            shape.inkStroke(creationDate: date.addingTimeInterval(Double(index) * strokeDateStep))
        }
        var representations = inkRepresentations(of: PKDrawing(strokes: drawing.strokes + shapeStrokes))
        do {
            representations[shapesTypeIdentifier] = try JSONEncoder().encode(ShapeSelection(inkStrokeCount: drawing.strokes.count, shapes: shapes))
        } catch {
            // A shape with a number JSON cannot hold: the shapes are pasted as the strokes that draw them.
            return representations
        }
        return representations
    }

    /// The page shapes on the pasteboard; nil without any.
    static func shapeSelection(of pasteboard: UIPasteboard = LassoPasteboard.pasteboard) -> ShapeSelection? {
        guard let data = pasteboard.data(forPasteboardType: shapesTypeIdentifier) else { return nil }
        // Another version's form is read as ink alone.
        return try? JSONDecoder().decode(ShapeSelection.self, from: data)
    }
}
#endif
