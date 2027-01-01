/**
 * File: PDFSectionLinks.swift
 * ---------------------------
 * Layer: Apple
 * Description: The /Link annotation over each picture of a note's section on a PDF page, kept in step with its
 *              picture, so every PDF reader follows it to the section, and the links of pages given a moved note's new
 *              place.
 *
 * Authors: Bahey Shalash
 * Version: 0.41
 * Date: 01/01/2027
 */

import Foundation
import PDFKit
import GraphiteCore

/// A section's picture is a stamp, which PDF readers do not follow; the standard gives links
/// to `/Link` annotations alone. Each such picture therefore has one `/Link` over it, named
/// after it and marked as its own (`sectionLinkOwnerKey`), with the section's address.
extension PDFPageManager {
    /// On the picture of a note's section: Obsidian's address of the section (`PDFPicture.sectionLinkAddress`).
    public static let sectionLinkKey = PDFAnnotationKey(rawValue: "GraphiteSectionLink")
    /// On the picture of a note's section: a digest of the section's text it shows (`PDFPicture.sectionTextDigest`).
    public static let sectionTextDigestKey = PDFAnnotationKey(rawValue: "GraphiteSectionTextDigest")
    /// On the `/Link` over a section's picture: the name of the picture it belongs to.
    public static let sectionLinkOwnerKey = PDFAnnotationKey(rawValue: "GraphiteSectionLinkOwner")

    /// After an edit of a page's objects: whatever moved, turned, replaced or removed a
    /// section's picture, its `/Link` follows (`PDFPageManager.apply`). Pictures replaced together get their links when they
    /// are put in order (`PDFReplacementsTogether`).
    static func synchronizeSectionLinks(after edit: PDFEdit, in document: PDFDocument) {
        guard edit.changesPageObjects, let pageIndex = edit.changedPageIndex, pageIndex >= 0, pageIndex < document.pageCount,
              let page = document.page(at: pageIndex), !edit.replacesObject || document.replacementsTogether == nil else { return }
        synchronizeSectionLinks(on: page)
    }

    /// The section address a picture's annotation keeps, without decoding its picture.
    public static func sectionLinkAddress(of annotation: PDFAnnotation) -> String? {
        guard let address = annotation.value(forAnnotationKey: sectionLinkKey) as? String, !address.isEmpty else { return nil }
        return address
    }

    /// The section a page's annotation links to, when it is a section's picture or its link.
    public static func sectionLink(of annotation: PDFAnnotation) -> SectionLink? {
        let isLinkOfPicture = annotation.value(forAnnotationKey: sectionLinkOwnerKey) != nil
        let address = sectionLinkAddress(of: annotation) ?? (isLinkOfPicture ? annotation.url?.absoluteString : nil)
        return address.flatMap(URL.init(string:)).flatMap(SectionLink.init(openingURL:))
    }

    /// Gives each section's picture on the page exactly one `/Link` over it with its address,
    /// and removes the links whose picture is gone or has moved. Links of other kinds and
    /// other applications' are left alone.
    static func synchronizeSectionLinks(on page: PDFPage) {
        let annotations = page.annotations
        var addressByPicture: [String: (address: String, bounds: CGRect)] = [:]
        for annotation in annotations where isPicture(annotation) {
            guard let name = annotation.persistentName, let address = sectionLinkAddress(of: annotation) else { continue }
            addressByPicture[name] = (address, annotation.bounds)
        }
        var linkedPictures = Set<String>()
        for link in annotations {
            guard let ownerName = link.value(forAnnotationKey: sectionLinkOwnerKey) as? String else { continue }
            if let picture = addressByPicture[ownerName], !linkedPictures.contains(ownerName),
               link.url?.absoluteString == picture.address, link.bounds == picture.bounds {
                linkedPictures.insert(ownerName)
            } else {
                page.removeAnnotation(link)
            }
        }
        for (name, picture) in addressByPicture.sorted(by: { left, right in left.key < right.key }) where !linkedPictures.contains(name) {
            guard let url = URL(string: picture.address) else { continue }
            page.addAnnotation(makeSectionLinkAnnotation(url: url, bounds: picture.bounds, ownerName: name))
        }
    }

    /// The edits that give each section picture of the document, each text box whose text links to a note, and each page's
    /// link to a recording its ink was written during, the address `rewrite` returns for its own; none for one `rewrite` leaves as it is (nil). They keep everything else, so the
    /// edits change only where they link, and the name of a note written out as the link's text (New Linked Note).
    public static func sectionLinkEdits(in document: PDFDocument, rewriting rewrite: (String) -> String?) -> [PDFEdit] {
        var edits: [PDFEdit] = []
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            let annotations = page.annotations
            if annotations.contains(where: { annotation in annotation.value(forAnnotationKey: textBoxLinkOwnerKey) != nil }) {
                for textBox in textBoxes(on: page) {
                    let relinked = textBox.relinked(rewriting: rewrite)
                    if relinked != textBox { edits.append(.replaceTextBox(textBox.reference(onPageAt: pageIndex), with: relinked)) }
                }
            }
            edits += inkRecordingEdits(forPageAt: pageIndex, annotations: annotations, rewriting: rewrite)
            guard annotations.contains(where: { annotation in sectionLinkAddress(of: annotation) != nil }) else { continue }
            for picture in pictures(on: page) {
                guard let address = picture.sectionLinkAddress, let newAddress = rewrite(address), newAddress != address else { continue }
                var relinked = picture
                relinked.sectionLinkAddress = newAddress
                edits.append(.replacePicture(picture.reference(onPageAt: pageIndex), with: relinked))
            }
        }
        return edits
    }

    private static func makeSectionLinkAnnotation(url: URL, bounds: CGRect, ownerName: String) -> PDFAnnotation {
        let link = PDFAnnotation(bounds: bounds, forType: .link, withProperties: nil)
        link.url = url
        let border = PDFBorder()
        border.lineWidth = 0
        link.border = border
        link.setPersistentName(ownerName + "-section-link")
        link.setValue(ownerName, forAnnotationKey: sectionLinkOwnerKey)
        return link
    }
}

extension PDFTextBox {
    /// The box with the addresses its text links to replaced by what `rewrite` returns for them; nil leaves one as it is.
    /// Text that is the linked note's name becomes its new name.
    public func relinked(rewriting rewrite: (String) -> String?) -> PDFTextBox {
        var changedText = false
        let relinkedRuns = runs.map { run in
            guard let link = run.attributes.link, let newAddress = rewrite(link.absoluteString), let newLink = URL(string: newAddress),
                  newLink != link else { return run }
            var attributes = run.attributes
            attributes.link = newLink
            guard let formerNote = SectionLink(openingURL: link), let note = SectionLink(openingURL: newLink), run.text == formerNote.title,
                  note.title != formerNote.title else { return PDFTextRun(text: run.text, attributes: attributes) }
            changedText = true
            return PDFTextRun(text: note.title, attributes: attributes)
        }
        guard relinkedRuns != runs else { return self }
        var relinked = self
        relinked.runs = relinkedRuns
        return changedText ? PDFTextBoxLayout.fitted(relinked) : relinked
    }
}
