/**
 * File: PDFAnnotationCoordinatorReplay.swift
 * ------------------------------------------
 * Layer: UI
 * Description: On the iPad and the iPhone, hides a page's canvas while a replay shows its ink.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

#if canImport(UIKit)
import PDFKit

extension PDFAnnotationCoordinator: PDFPageInkHiding {
    /// The canvas keeps its drawing and its history, and is only clear; one made or shown again for the page is too
    /// (`configure(_:)`).
    func setInkHidden(_ isHidden: Bool, on page: PDFPage) {
        let identifier = ObjectIdentifier(page)
        if isHidden { pagesWithHiddenInk.insert(identifier) } else { pagesWithHiddenInk.remove(identifier) }
        canvasesByPage[identifier]?.overlayView?.isInkHidden = isHidden
    }
}
#endif
