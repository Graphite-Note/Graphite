/**
 * File: PDFViewPageObserver.swift
 * -------------------------------
 * Layer: UI
 * Description: Follows the page a PDF view shows and its scrolling, on the iPad, the iPhone and the Mac.
 *
 * Authors: Bahey Shalash
 * Version: 0.3
 * Date: 23/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteCore
import GraphiteApple

/// Follows what a PDF view shows, on both platforms.
///
/// The session's current page stays on the page in view: page actions, the page field and
/// "Open in PDF View" act on it. Form fields on the pages shown are made read-only in the
/// live document. Graphite records no edit for a typed value, so a save, which replays the
/// recorded edits on the file as it was read, would drop the value without a word.
@MainActor
final class PDFViewPageObserver: NSObject {
    private let session: PDFSession
    private weak var view: PDFView?
    private var notificationObservers: [NSObjectProtocol] = []

    init(session: PDFSession, view: PDFView) {
        self.session = session
        self.view = view
        super.init()
        notificationObservers = [
            NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateCurrentPage() }
            },
            NotificationCenter.default.addObserver(forName: .PDFViewVisiblePagesChanged, object: view, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.makeFormFieldsReadOnlyOnVisiblePages() }
            },
        ]
        makeFormFieldsReadOnlyOnVisiblePages()
    }

    func stop() {
        for observer in notificationObservers { NotificationCenter.default.removeObserver(observer) }
        notificationObservers.removeAll()
    }

    func updateCurrentPage() {
        guard let view, let page = view.currentPage else { return }
        let pageIndex = session.document.index(for: page)
        if pageIndex != NSNotFound { session.setCurrentPageIndex(pageIndex, shownBy: view) }
    }

    /// Reads PDFKit's annotations only of the pages that hold form fields (`PDFFormFieldPages`): reading them makes
    /// every annotation of the page, each stroke of a handwritten page among them.
    func makeFormFieldsReadOnlyOnVisiblePages() {
        guard let pageIndicesInView = view?.pageIndicesInView else { return }
        for page in pageIndicesInView.compactMap({ pageIndex in session.document.page(at: pageIndex) })
        where PDFFormFieldPages.mayHaveFormField(page, in: session.document, pageNumbers: session.formFieldPageNumbers) {
            // PDFKit reports the subtype without the leading slash of `PDFAnnotationSubtype`.
            for annotation in page.annotations where annotation.type == "Widget" && !annotation.isReadOnly {
                annotation.isReadOnly = true
            }
        }
    }
}
