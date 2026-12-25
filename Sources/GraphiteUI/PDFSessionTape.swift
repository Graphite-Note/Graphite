/**
 * File: PDFSessionTape.swift
 * --------------------------
 * Layer: UI
 * Description: Tape on PDF pages: the strip under a point, uncovering and covering one strip or a page's strips, which
 *              never changes the PDF, the colour kept for the next strip, and the More menu's items for a page's tape.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 25/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteCore
import GraphiteApple

extension PDFShape {
    /// What the steps of the history and the menus call the shape: "Move Tape", "Delete Shape".
    var stepNoun: String { isTape ? "Tape" : "Shape" }
}

/// Strips of tape (`PDFShape.isTape`) are added, moved, recoloured and deleted as shapes are (`PDFSessionShapes.swift`).
/// Uncovering one is only how the page is looked at: it makes no edit, so the PDF has nothing to save and nothing to undo.
extension PDFSession {
    private var tapeCovering: PDFTapeCovering? { (document as? PDFShownDocument)?.tapeCovering }

    /// The page's strips of tape, the lowest first.
    func tapeAnnotations(on page: PDFPage) -> [PDFAnnotation] {
        page.annotations.filter { annotation in PDFShape.isTape(annotation) }
    }

    /// The topmost strip of tape at a point of the page, covering or uncovered, in the page's coordinates.
    func tapeAnnotation(at pagePoint: CGPoint, on page: PDFPage, tolerance: CGFloat = 0) -> PDFAnnotation? {
        page.annotations.last { annotation in
            PDFShape.isTape(annotation) && PDFShape(annotation: annotation)?.contains(pagePoint, tolerance: tolerance) == true
        }
    }

    /// Uncovers strips of a page or covers them again, in every view of the PDF.
    func setTapeUncovered(_ isUncovered: Bool, _ strips: [PDFAnnotation], on page: PDFPage) {
        guard let tapeCovering else { return }
        let changing = strips.filter { strip in tapeCovering.isUncovered(strip) != isUncovered }
        guard !changing.isEmpty else { return }
        for strip in changing { tapeCovering.setUncovered(isUncovered, strip) }
        // The views that draw the objects over the ink themselves, then those that leave them to PDFKit.
        tapeCoveringDidChange()
        for viewer in shownViewers { viewer.view?.shownAnnotationLayers?.redraw(changing) }
    }

    /// Uncovers a strip that covers, or covers it again.
    func toggleTape(_ strip: PDFAnnotation, on page: PDFPage) {
        setTapeUncovered(!strip.isUncoveredTape, [strip], on: page)
    }
}

/// The colour of the next strip of tape laid on the iPad and the iPhone, kept on the device. The Mac's Shapes row keeps
/// its own with the look of its next shape (`PDFMarkupShapeStyle`).
enum PDFTapeColorChoice {
    static let preferenceKey = "GraphitePDFTapeColor"

    static func stored(in preferences: UserDefaults) -> PDFTextColor {
        preferences.string(forKey: preferenceKey).flatMap { hex in PDFTextColor(hex: hex) } ?? PDFShape.defaultTapeColor
    }

    static func store(_ color: PDFTextColor, in preferences: UserDefaults) {
        preferences.set(color.hex, forKey: preferenceKey)
    }

    /// The colours offered for tape: its own, white, which hides a label on white paper, then black and the favourite colours.
    static func choices(storedPalette: Data?, including currentColor: PDFTextColor? = nil) -> [(name: String, color: PDFTextColor)] {
        let white = PDFTextColor(red: 1, green: 1, blue: 1)
        let ownColors = [(name: "Masking Tape", color: PDFShape.defaultTapeColor), (name: "White", color: white)]
        let shapeColors = PDFMarkupRowColors.choices(storedPalette: storedPalette, including: currentColor)
        return ownColors + shapeColors.filter { choice in
            !ownColors.contains { own in own.name == choice.name || own.color == choice.color }
        }
    }
}

/// Uncover All Tape and Cover All Tape for the page shown, in the PDF's More menu; nothing shows on a page without tape.
/// They stay on a PDF that takes no changes, as uncovering makes none.
struct PDFPageTapeMenuItems: View {
    let session: PDFSession
    let viewer: PDFSessionViewer

    var body: some View {
        // Read again as tape is added, uncovered or covered.
        let _ = (session.changeVersion, session.tapeCoveringVersion)
        if let page = session.document.page(at: viewer.pageIndex) {
            let strips = session.tapeAnnotations(on: page)
            if !strips.isEmpty {
                let uncoveredCount = strips.count(where: { strip in strip.isUncoveredTape })
                Section("This Page's Tape") {
                    Button("Uncover All Tape", systemImage: "eye") { session.setTapeUncovered(true, strips, on: page) }
                        .disabled(uncoveredCount == strips.count)
                    Button("Cover All Tape", systemImage: "eye.slash") { session.setTapeUncovered(false, strips, on: page) }
                        .disabled(uncoveredCount == 0)
                }
            }
        }
    }
}
