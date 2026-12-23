/**
 * File: PDFLinkClicks.swift
 * -------------------------
 * Layer: UI
 * Description: Web and app addresses a PDF page links to: a note's section of the vault opens beside the PDF in
 *              Graphite, which registers no obsidian:// scheme, and so does a file the page names by its place beside
 *              the PDF; every other address opens as PDFKit opens it, a web address written without its scheme too.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 22/12/2026
 */

import Foundation
import PDFKit
import GraphiteApple
import GraphiteCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The PDF view's delegate for its links to addresses and other files. Links to pages of the PDF are followed by PDFKit
/// itself and never reach it. A file a page names is opened by Graphite, in the vault, or not at all: a PDF can come from
/// anyone, and the system would start an app or run a script it names.
@MainActor
// PDFKit calls its view's delegate on the main thread, where the view lives; the protocol
// predates Swift's actors and does not say so.
final class PDFLinkClicks: NSObject, @preconcurrency PDFViewDelegate {
    var sectionLinks: PDFSectionLinkActions?
    /// The PDF shown, whose window opens the files its pages name when no pane does: a PDF embedded in a note.
    private weak var session: PDFSession?

    init(session: PDFSession? = nil, sectionLinks: PDFSectionLinkActions? = nil) {
        self.session = session
        self.sectionLinks = sectionLinks
    }

    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        if let sectionLinks, SectionLink(openingURL: url) != nil {
            sectionLinks.openAddress(url)
            return
        }
        if let address = Self.addressOfFile(url, of: sender.document) {
            openFile(at: Self.link(in: sender) { action in (action as? PDFActionURL)?.url == url }.flatMap(PDFLinkedFile.address(of:)) ?? address)
            return
        }
        let url = Self.completeWebAddress(url)
        #if canImport(UIKit)
        UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.open(url)
        #endif
    }

    /// A link to a place in another PDF, which PDFKit gives without its page.
    func pdfViewOpenPDF(_ sender: PDFView, forRemoteGoToAction action: PDFActionRemoteGoTo) {
        let link = Self.link(in: sender) { linkAction in linkAction === action }
        guard let address = link.flatMap(PDFLinkedFile.address(of:)) ?? Self.addressOfFile(action.url, of: sender.document) else { return }
        openFile(at: address)
    }

    private func openFile(at address: String) {
        (sectionLinks?.openNeighbour ?? session?.openNeighbour)?(address)
    }

    /// The link clicked, on one of the pages in view: PDFKit gives what the link does, not the link.
    private static func link(in view: PDFView, whoseAction isClicked: (PDFAction) -> Bool) -> PDFAnnotation? {
        for page in view.visiblePages {
            if let link = page.annotations.first(where: { annotation in annotation.action.map(isClicked) ?? false }) { return link }
        }
        return nil
    }

    /// `www.example.org/a`, as many PDFs write their web links: no app opens an address without a scheme, and Obsidian
    /// adds the same one.
    static func completeWebAddress(_ url: URL) -> URL {
        guard isWebAddressWithoutScheme(url) else { return url }
        return URL(string: "http://" + url.absoluteString) ?? url
    }

    private static func isWebAddressWithoutScheme(_ url: URL) -> Bool {
        url.scheme == nil && url.absoluteString.lowercased().hasPrefix("www.")
    }

    /// The address, from the PDF's own folder, of a file a page names by its place beside the PDF: `Exercises/Sheet%202.pdf`,
    /// or the whole `file:` address a page names. Nil for every other address. PDFKit completes some of these links with the
    /// folder of the file it reads, which is Graphite's private copy, where the other file never is.
    static func addressOfFile(_ url: URL, of document: PDFDocument?) -> String? {
        if url.isFileURL {
            guard let folder = document?.documentURL?.deletingLastPathComponent().absoluteString,
                  url.absoluteString.hasPrefix(folder) else { return url.absoluteString }
            return String(url.absoluteString.dropFirst(folder.count))
        }
        guard url.scheme == nil, !url.path.isEmpty, !isWebAddressWithoutScheme(url) else { return nil }
        return url.absoluteString
    }
}
