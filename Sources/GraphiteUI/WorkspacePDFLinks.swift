/**
 * File: WorkspacePDFLinks.swift
 * -----------------------------
 * Layer: UI
 * Description: The open vault's links to PDFs: the links written for a page, a highlight or selected text, following
 *              one to its page and its place on it, and opening a file a PDF's page links to.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import GraphiteApple
import GraphiteCore

extension WorkspaceModel {
    /// A link to a page of a PDF, as Obsidian writes it (`[[Paper.pdf#page=3|Paper, p.3]]`),
    /// for `note`, or for the PDF's own folder when no note is given.
    func pdfPageLink(to pdf: VaultPath, pageIndex: Int, for note: VaultPath?) async -> String {
        PDFCitation.pageLink(linkTarget: await pdfLinkTarget(for: pdf, from: note), displayName: pdf.stem, pageNumber: pageIndex + 1,
                             usesWikilinks: vaultSettings.usesWikilinks)
    }

    /// A link to marked or selected text of a PDF, showing the text or, with `showsText`
    /// false, the file and page, as under a quote.
    func pdfTextLink(to pdf: VaultPath, _ linkedText: PDFLinkedText, showsText: Bool, for note: VaultPath?) async -> String {
        guard let place = linkedText.place else { return await pdfPageLink(to: pdf, pageIndex: linkedText.pageIndex, for: note) }
        return PDFCitation.placeLink(linkTarget: await pdfLinkTarget(for: pdf, from: note), displayName: pdf.stem, place: place,
                                     quotedText: showsText ? linkedText.text : nil, usesWikilinks: vaultSettings.usesWikilinks)
    }

    private func pdfLinkTarget(for pdf: VaultPath, from note: VaultPath?) async -> String {
        await linkTarget(for: pdf, from: note ?? pdf, isForWikilink: vaultSettings.usesWikilinks)
    }

    /// Opens a file a PDF's page links to, on the other side of the split, the PDF keeping its own, or says that it is not
    /// in the vault. Unlike a note's link, one to a file that is not there makes no note.
    /// - Parameter address: Percent-encoded, from the PDF's own folder: `Exercises/Sheet%202.pdf#page=3`; or a `file:` address.
    func openNeighbour(at address: String, ofPDF pdf: VaultPath) async {
        let location = URL(string: address).flatMap { url in url.isFileURL ? url : nil }
        let target: String? = if let location {
            vaultPath(for: location).map { file in WikiLinkResolver.markdownTarget(for: file, fragment: location.fragment(percentEncoded: true)) }
        } else {
            // Written so that only the PDF's own folder answers, not a file of the same name elsewhere in the vault.
            WikiLinkResolver.isExplicitlyRelative(address) ? address : "./" + address
        }
        guard let target, let file = await resolveLink(target, from: pdf, isWiki: false) else {
            errorMessage = "“\(location?.path ?? address.removingPercentEncoding ?? address)”, which “\(pdf.name)” links to, is not in this vault."
            return
        }
        await follow(await targetWithPageOfNamedPlace(target, in: file), from: pdf, isWiki: false, placement: .otherGroup)
    }

    /// A link to a place of a PDF by its name, as LaTeX writes one, with the page and the place it stands for; another link
    /// as it is.
    private func targetWithPageOfNamedPlace(_ target: String, in file: VaultPath) async -> String {
        let parts = target.split(separator: "#", maxSplits: 1).map(String.init)
        guard parts.count == 2, DocumentKind(path: file) == .pdf, let name = PDFLinkedFile.placeName(inFragment: parts[1]),
              let root = folderAccess?.root, let fileLocation = try? file.url(in: root) else { return target } // A path outside the vault names no file.
        let fragment = await Task.detached(priority: .userInitiated) { PDFLinkedFile.fragment(ofPlaceNamed: name, inFileAt: fileLocation) }.value
        return parts[0] + (fragment.map { fragment in "#" + fragment } ?? "")
    }

    /// Opens a PDF as a link's part after `#` asks: at its page (`page=3`), with the
    /// highlight, rectangle or point it names in view. A place that is not there any more
    /// leaves the page as it opened.
    /// - Returns: The tab showing the PDF, or nil when it could not be opened.
    @discardableResult
    func openPDF(_ path: VaultPath, atLinkFragment fragment: String?, placement: TabPlacement, takesFocus: Bool) async -> UUID? {
        let options = fragment.map(PDFEmbedOptions.init(fragment:)) ?? PDFEmbedOptions()
        let tabID = await open(path, placement: placement, pdfPageIndex: options.startPageNumber.map { number in number - 1 }, takesFocus: takesFocus)
        guard let place = options.place, let tabID, let document = tabDocuments[tabID], document.loadedPath == path,
              let session = document.pdfSession else { return tabID }
        var annotationRectangle: CGRect?
        if let annotation = place.annotation {
            let location = session.location
            annotationRectangle = await Task.detached(priority: .userInitiated) {
                PDFAnnotationObjectLookup.rectangle(of: annotation, inFileAt: location)
            }.value
            // The tab may show another file by now.
            guard document.pdfSession === session else { return tabID }
        }
        guard let page = session.document.page(at: place.pageNumber - 1) else { return tabID }
        if let region = PDFLinkedRegion(place, annotationRectangle: annotationRectangle, on: page) {
            document.pdfViewer.show(PDFLinkedPlace(page: page, target: .region(region)), of: session)
        } else if let topLeft = place.topLeft, let point = PDFLinkedPlace.point(topLeft, on: page) {
            document.pdfViewer.show(PDFLinkedPlace(page: page, target: .topOfView(point)), of: session)
        }
        return tabID
    }
}
