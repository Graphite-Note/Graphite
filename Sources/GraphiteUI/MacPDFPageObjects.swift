/**
 * File: MacPDFPageObjects.swift
 * -----------------------------
 * Layer: UI
 * Description: The objects of a PDF page that the Mac's page tools choose, as one list in reading order: text boxes, notes,
 *              shapes, pictures and signatures, for the Tab key and for VoiceOver.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 24/12/2026
 */

#if os(macOS)
import AppKit
import GraphiteApple
import GraphiteCore
import PDFKit

/// One object of a page, as it was when the list was read: a change of it puts another annotation in its place.
struct MacPDFPageObject {
    enum Kind: CaseIterable {
        case textBox, note, shape, picture, signature

        /// The tool of the markup row that chooses the object.
        var tool: PDFMarkupTool {
            switch self {
            case .textBox: .textBox
            case .note: .note
            case .shape: .shapes
            case .picture: .pictures
            case .signature: .sign
            }
        }

        var title: String {
            switch self {
            case .textBox: "Text Box"
            case .note: "Note"
            case .shape: "Shape"
            case .picture: "Picture"
            case .signature: "Signature"
            }
        }

        /// The kind of an annotation, without reading its picture or its text; nil for what no page tool chooses.
        init?(of annotation: PDFAnnotation) {
            if annotation.type == PDFTextBox.annotationTypeName {
                self = .textBox
            } else if PDFNote.isNote(annotation) {
                self = .note
            } else if PDFShape.isShape(annotation) {
                self = .shape
            } else if PDFPageManager.isPicture(annotation) {
                self = .picture
            } else {
                return nil
            }
        }
    }

    enum Reference {
        case annotation(PDFAnnotation)
        /// A signature: the strokes of the page's ink that share this date (`PDFSignatureInk`).
        case ink(creationDate: Date)
    }

    let kind: Kind
    let page: PDFPage
    let reference: Reference
    /// The rectangle around it, in the page's coordinates.
    let bounds: CGRect

    init(kind: Kind, annotation: PDFAnnotation, page: PDFPage) {
        self.kind = kind
        self.page = page
        reference = .annotation(annotation)
        bounds = annotation.bounds
    }

    init(signatureCreatedAt creationDate: Date, bounds: CGRect, page: PDFPage) {
        kind = .signature
        self.page = page
        reference = .ink(creationDate: creationDate)
        self.bounds = bounds
    }

    var annotation: PDFAnnotation? {
        switch reference {
        case .annotation(let annotation): annotation
        case .ink: nil
        }
    }

    /// Whether both are the same object of the page, also after a change of it: by its name, or, for another application's
    /// object without one, by being the same annotation.
    func isSame(as other: MacPDFPageObject) -> Bool {
        guard kind == other.kind, page === other.page else { return false }
        switch (reference, other.reference) {
        case (.annotation(let annotation), .annotation(let otherAnnotation)):
            if annotation === otherAnnotation { return true }
            guard let name = annotation.persistentName else { return false }
            return name == otherAnnotation.persistentName
        case (.ink(let creationDate), .ink(let otherCreationDate)):
            return PDFSignatureInk.isSameDate(creationDate, otherCreationDate)
        case (.annotation, .ink), (.ink, .annotation): return false
        }
    }

    /// What VoiceOver says it is: the text of a text box or a note, or which shape it is.
    var spokenName: String {
        guard let annotation else { return kind.title }
        switch kind {
        case .textBox: return Self.spokenText(of: PDFTextBox(annotation: annotation)?.plainText) ?? "Empty Text Box"
        case .note: return Self.spokenText(of: PDFNote(annotation: annotation)?.contents) ?? "Empty Note"
        case .shape: return PDFShape.isTape(annotation) ? "Tape" : PDFShape(annotation: annotation)?.kind.title ?? kind.title
        case .picture, .signature: return kind.title
        }
    }

    /// A long text box is told by its beginning: its name is said each time it is chosen or moved.
    private static let longestSpokenText = 200

    private static func spokenText(of text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed.count > longestSpokenText ? trimmed.prefix(longestSpokenText) + "…" : trimmed
    }
}

/// Lists the objects of a page when they are asked for. It reads the page's ink for signatures again only once the page
/// has changed.
@MainActor
final class MacPDFPageObjectReader {
    private weak var session: PDFSession?
    /// The dates of signatures the Sign tool knows: one of a single stroke looks as handwriting does.
    var knownSignatureDates: () -> [Date] = { [] }

    private final class PageSignatures {
        let editCount: Int
        let knownDates: [Date]
        let objects: [MacPDFPageObject]

        init(editCount: Int, knownDates: [Date], objects: [MacPDFPageObject]) {
            self.editCount = editCount
            self.knownDates = knownDates
            self.objects = objects
        }
    }

    private let signaturesOfPages = NSMapTable<PDFPage, PageSignatures>.weakToStrongObjects()

    init(session: PDFSession) {
        self.session = session
    }

    /// The page's text boxes, notes, shapes, pictures and signatures in the order they are read.
    func objects(on page: PDFPage) -> [MacPDFPageObject] {
        let objects = annotationObjects(on: page) + signatures(on: page)
        let cropBox = page.bounds(for: .cropBox)
        let shownFrames = objects.map { object in
            PDFShownPage.shownRectangle(of: object.bounds, cropBox: cropBox, quarterTurnsClockwise: page.rotation / 90)
        }
        return PDFObjectReadingOrder.positions(ofShownFrames: shownFrames).map { position in objects[position] }
    }

    private func annotationObjects(on page: PDFPage) -> [MacPDFPageObject] {
        var namesListed: Set<String> = []
        return page.annotations.compactMap { annotation in
            guard annotation.shouldDisplay, let kind = MacPDFPageObject.Kind(of: annotation), canBeChosen(annotation, of: kind, on: page) else { return nil }
            // Two annotations of one name are one object to the tools, which find it by its name.
            if let name = annotation.persistentName, !namesListed.insert(name).inserted { return nil }
            return MacPDFPageObject(kind: kind, annotation: annotation, page: page)
        }
    }

    /// Whether choosing the annotation chooses it and not another one. Of two boxes without names in one place only the
    /// upper one can be: Tab would come back to it again and again.
    private func canBeChosen(_ annotation: PDFAnnotation, of kind: MacPDFPageObject.Kind, on page: PDFPage) -> Bool {
        switch kind {
        case .textBox:
            guard let session, let box = PDFTextBox(annotation: annotation) else { return false }
            return annotation.persistentName != nil || PDFTextBoxSelection(box: box, page: session.historyPage(for: page)).annotation(on: page) === annotation
        case .note, .signature: return true
        case .shape: return PDFShape(annotation: annotation) != nil
        case .picture: return annotation.persistentName != nil
        }
    }

    private func signatures(on page: PDFPage) -> [MacPDFPageObject] {
        guard let session else { return [] }
        let editCount = session.editCount(of: page), knownDates = knownSignatureDates()
        if let read = signaturesOfPages.object(forKey: page), read.editCount == editCount, read.knownDates == knownDates { return read.objects }
        let objects = readSignatures(on: page, knownDates: knownDates, session: session)
        signaturesOfPages.setObject(PageSignatures(editCount: editCount, knownDates: knownDates, objects: objects), forKey: page)
        return objects
    }

    private func readSignatures(on page: PDFPage, knownDates: [Date], session: PDFSession) -> [MacPDFPageObject] {
        guard let ink = try? session.pointerInk(on: page, cached: nil), !ink.drawing.strokes.isEmpty, // Unreadable ink has no signature to choose.
              let coordinates = try? PDFPointerInk.coordinates(of: page.bounds(for: .cropBox)) else { return [] } // Nor has a page with no size.
        return PDFSignatureInk.placementDates(in: ink.drawing, knownDates: knownDates).compactMap { creationDate in
            guard let frame = PDFSignatureInk.frame(ofStrokesCreatedAt: creationDate, in: ink.drawing) else { return nil }
            return MacPDFPageObject(signatureCreatedAt: creationDate, bounds: PDFSignatureInk.pageRectangle(of: frame, in: coordinates), page: page)
        }
    }
}
#endif
