/**
 * File: PDFLinkActions.swift
 * --------------------------
 * Layer: UI
 * Description: Links to pages, highlights and selected text, and quotes, for notes, offered in the menus of a PDF's
 *              selected text and highlights.
 *
 * Authors: Bahey Shalash
 * Version: 0.6
 * Date: 27/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteApple
import GraphiteCore

/// Links to pages, highlights and selected text, and quotes, for notes.
struct PDFLinkActions {
    /// Copies a link to the page (zero-based).
    let copyLink: (_ pageIndex: Int) -> Void
    /// Copies a link to selected text or to a highlight, showing the text.
    let copyTextLink: (PDFLinkedText) -> Void
    /// Copies the selected text as a quote followed by a link to it.
    let copyQuote: (PDFLinkedText) -> Void
    /// Inserts the quote into the note open on the other side, named `noteName`.
    let quoteInNote: ((PDFLinkedText) -> Void)?
    let noteName: String?
    /// Live views of parts of its pages, for notes.
    var liveView: PDFLiveViewActions? = nil
    /// Adds a picture taken with the lasso to that note, as an attachment.
    var addImageToNote: ((_ pngData: Data, _ name: String) -> Void)? = nil
    /// Draws and opens the sections of the vault's notes that pages link to.
    var sectionLinks: PDFSectionLinkActions? = nil
    /// Makes a note for a page (zero-based), with links both ways, on the other side; nil where the page cannot be written on.
    var newLinkedNote: ((_ pageIndex: Int) -> Void)? = nil
    /// Finds and opens the notes that link to a highlight, for the list of them.
    var markNotes: PDFMarkNoteActions? = nil

    /// The menu title of a mark's link: "Copy Link to Highlight".
    static func copyLinkTitle(for kind: PDFMarkupKind) -> String { "Copy Link to \(kind.title)" }

    /// The mark all of a selection's text is in, for a menu where marks have none of their
    /// own: a PDF only read, as on the iPhone.
    static func mark(around selection: PDFSelection, on page: PDFPage) -> PDFAnnotation? {
        let bounds = selection.bounds(for: page)
        guard let mark = page.markupAnnotation(at: CGPoint(x: bounds.midX, y: bounds.midY)),
              mark.bounds.insetBy(dx: -selectionTolerance, dy: -selectionTolerance).contains(bounds) else { return nil }
        return mark
    }

    /// How far a selection's rectangle may reach past its mark's, in points.
    private static let selectionTolerance: CGFloat = 4

    /// Where the lasso's pictures of the page can be added: the note open beside the PDF.
    var noteDestination: LassoNoteDestination? {
        guard let addImageToNote, let noteName else { return nil }
        return LassoNoteDestination(noteName: noteName, addImage: addImageToNote)
    }
}

#if canImport(UIKit)
import UIKit

extension PDFLinkActions {
    /// The menu items for text selected in a PDF; none without any.
    ///
    /// - Parameter picture: A part of a page as a picture, for a live view copied to where only a picture goes.
    @MainActor func menuElements(for selection: PDFSelection, in document: PDFDocument,
                                 picture: @escaping @MainActor (PDFLinkPlace) -> UIImage? = { _ in nil }) -> [UIMenuElement] {
        guard let selectedText = PDFLinkedText(selection: selection, in: document),
              let page = document.page(at: selectedText.pageIndex) else { return [] }
        var elements: [UIMenuElement] = [
            UIAction(title: "Copy Link to Selection", image: UIImage(systemName: "link")) { _ in copyTextLink(selectedText) },
            UIAction(title: "Copy Link to Page", image: UIImage(systemName: "link")) { _ in copyLink(selectedText.pageIndex) },
            UIAction(title: "Copy as Quote", image: UIImage(systemName: "text.quote")) { _ in copyQuote(selectedText) },
        ]
        if let mark = Self.mark(around: selection, on: page), let markElement = menuElement(for: mark, on: page, in: document) {
            elements.insert(markElement, at: 0)
        }
        if let quoteInNote, let noteName {
            elements.append(UIAction(title: "Quote in “\(noteName)”", image: UIImage(systemName: "text.badge.plus")) { _ in quoteInNote(selectedText) })
        }
        if let liveView, let place = selectedText.place { elements.append(liveView.menuElement(for: place) { picture(place) }) }
        return elements
    }

    /// The menu item that copies a link to a highlight, underline or strikethrough.
    @MainActor func menuElement(for mark: PDFAnnotation, on page: PDFPage, in document: PDFDocument) -> UIMenuElement? {
        guard let kind = PDFMarkupKind(annotationType: mark.type), let markedText = PDFLinkedText(mark: mark, on: page, in: document) else { return nil }
        return UIAction(title: Self.copyLinkTitle(for: kind), image: UIImage(systemName: "link")) { _ in copyTextLink(markedText) }
    }
}
#endif
