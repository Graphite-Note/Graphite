/**
 * File: PDFSessionShapes.swift
 * ----------------------------
 * Layer: UI
 * Description: Rectangles, ovals, lines, arrows, polygons and polylines on PDF pages: found under a point, added, changed and deleted,
 *              each change an ordinary edit that saving replays and one step of the PDF's history.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 24/12/2026
 */

import Foundation
import PDFKit
import GraphiteApple

/// Shapes on PDF pages, Graphite's and other applications' `/Square`, `/Circle`, `/Line`, `/Polygon` and `/PolyLine`.
extension PDFSession {
    /// The topmost shape's annotation at a point of the page, in the page's coordinates.
    func shapeAnnotation(at pagePoint: CGPoint, on page: PDFPage, tolerance: CGFloat) -> PDFAnnotation? {
        page.annotations.last { annotation in
            PDFShape(annotation: annotation)?.contains(pagePoint, tolerance: tolerance) == true
        }
    }

    /// The shape named `name` on the page, as Graphite names every shape it writes.
    func shapeAnnotation(named name: String, on page: PDFPage) -> PDFAnnotation? {
        page.annotations.first { annotation in PDFShape.isShape(annotation) && annotation.persistentName == name }
    }

    /// Draws a shape on the page, as one step named after its kind ("Add Rectangle"), or "Add Tape" for a strip of tape.
    func addShape(_ shape: PDFShape, on page: PDFPage) throws {
        try transitionShape(from: nil, to: shape, on: historyPage(for: page), firstReference: nil,
                            actionName: "Add \(shape.isTape ? "Tape" : shape.kind.title)")
    }

    /// Puts `next` in the place of a shape on the page, or deletes it when `next` is nil, as
    /// one step named `actionName`, or part of the step of `run`.
    func changeShape(_ annotation: PDFAnnotation, on page: PDFPage, to next: PDFShape?, actionName: String,
                     joining run: PDFHistoryStepRun? = nil) throws {
        guard let (annotation, page) = annotationNow(annotation, on: page) else { return }
        let pageIndex = document.index(for: page)
        guard pageIndex != NSNotFound, var previous = PDFShape(annotation: annotation) else { return }
        // Read again, an unnamed shape of another application gets a new name each time: it takes the one of what replaces
        // it, so that no change makes no step and the shape Undo puts back is still the selected one.
        if annotation.persistentName == nil, let next { previous.name = next.name }
        guard previous != next else { return }
        // No control changes a shape's opacity, so what replaces it is as opaque as it was.
        previous.opacity = PDFShapeOpacity(of: annotation)
        var next = next
        next?.opacity = previous.opacity
        // The annotation as it is in the file: another application's shape may have no name,
        // and is found by its subtype and rectangle the first time. Undo and redo name it.
        let reference = PDFAnnotationReference(annotation: annotation, pageIndex: pageIndex)
        try transitionShape(from: previous, to: next, on: historyPage(for: page), firstReference: reference, actionName: actionName,
                            joining: run)
    }

    private func transitionShape(from previous: PDFShape?, to next: PDFShape?, on page: PDFHistoryPage, firstReference: PDFAnnotationReference?,
                                 actionName: String, joining run: PDFHistoryStepRun? = nil) throws {
        // A deleted shape goes back where it was among the page's layers.
        let formerPosition: Int? = if next == nil, let pageOfShape = page.page, let firstReference {
            PDFPageManager.stackingPosition(of: firstReference, on: pageOfShape)
        } else {
            nil
        }
        try applyShapeTransition(from: previous, to: next, on: page, reference: firstReference)
        registerStep(named: actionName, joining: run) { session in
            try session.applyShapeTransition(from: next, to: previous, on: page, reference: nil)
            if let previous, next == nil {
                let pageIndex = try session.currentIndex(of: page)
                try session.putBack(PDFAnnotationReference(pageIndex: pageIndex, name: previous.name, annotationType: previous.kind.annotationTypeName,
                                                           bounds: previous.bounds), at: formerPosition)
            }
        } redo: { session in
            try session.applyShapeTransition(from: previous, to: next, on: page, reference: nil)
        }
    }

    /// - Parameter reference: Finds `previous` on the page; by its name when nil.
    private func applyShapeTransition(from previous: PDFShape?, to next: PDFShape?, on historyPage: PDFHistoryPage,
                                      reference: PDFAnnotationReference?) throws {
        let pageIndex = try currentIndex(of: historyPage)
        func previousReference(_ shape: PDFShape) -> PDFAnnotationReference {
            reference ?? PDFAnnotationReference(pageIndex: pageIndex, name: shape.name, annotationType: shape.kind.annotationTypeName, bounds: shape.bounds)
        }
        switch (previous, next) {
        case (nil, nil): return
        case (nil, let added?): try apply(.addShape(page: pageIndex, shape: added))
        case (let removed?, nil): try apply(.removeAnnotation(previousReference(removed)))
        case (let replaced?, let replacement?): try apply(.replaceShape(previousReference(replaced), with: replacement))
        }
    }
}
