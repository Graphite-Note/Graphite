/**
 * File: PDFAnnotationLayerRedraw.swift
 * ------------------------------------
 * Layer: UI
 * Description: Draws the layers PDFKit keeps of a page's annotations again when what an annotation draws has changed while
 *              the annotation has not: tape uncovered, or ink the page's own layer draws from now on, or no longer.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 25/12/2026
 */

import PDFKit

/// PDFKit draws an annotation's layer again when one of the annotation's own values is set. `annotationsChanged(on:)` does
/// not draw it (measured on macOS 27.2: no drawing, where setting the colour it already has drew it), so on the Mac tape
/// that was clicked still covered its words until its page was scrolled away and back (HUNT-1913).
extension PDFAnnotationLayerResolution {
    /// The scale of a layer whose drawing is not what its annotation draws now. No layer is kept at it, so the next look
    /// (`update()`) draws the layer again, in its share of a frame.
    static let undrawnContentsScale: CGFloat = 0.5

    /// Draws these annotations' layers again at once, as they are few.
    func redraw(_ annotations: [PDFAnnotation]) {
        for layer in layers(where: { annotation in annotations.contains { redrawn in redrawn === annotation } }) { layer.setNeedsDisplay() }
    }

    /// The page's strokes draw from now on what they did not draw, or nothing where they did. A page can hold thousands: those
    /// that draw nothing are emptied at once, which costs nothing, and the others are drawn over the next frames.
    func pagesInkChangedHands(on page: PDFPage) {
        let inkLayers = layers { annotation in annotation.page === page && annotation.type == Self.inkTypeName }
        for layer in inkLayers {
            layer.contentsScale = Self.undrawnContentsScale
            if Self.annotation(drawnBy: layer)?.isDrawnByPageInkLayer == true { layer.setNeedsDisplay() }
        }
        if !inkLayers.isEmpty { somethingShownChanged() }
    }

    private static let inkTypeName = "Ink"
}

extension PDFView {
    /// What keeps this view's annotation layers; nil in a PDFKit view that is not Graphite's own.
    var shownAnnotationLayers: PDFAnnotationLayerResolution? {
        #if canImport(UIKit)
        (self as? GraphitePDFDisplayView)?.annotationLayerResolution
        #else
        (self as? GraphiteMacPDFView)?.annotationLayerResolution
        #endif
    }
}
