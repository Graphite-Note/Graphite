/**
 * File: PDFSessionViewer.swift
 * ----------------------------
 * Layer: UI
 * Description: One view of an open PDF: the page and place it shows and the PDFKit view showing it, so one PDF can
 *              show on both sides of a split, each side on a page of its own.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 15/12/2026
 */

import Foundation
import Observation
import PDFKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteCore

/// What one view of a PDF shows: its page, the place it was left at, and the PDFKit view and, on the iPad, the Pencil
/// canvases that show it.
///
/// A PDF open on both sides of a split is one `PDFSession`, with one document, one undo history and one save, and a
/// viewer for each side (`TabDocument.pdfViewer`). The session's `currentPageIndex`, `keptPlace`, `pdfView` and the
/// rest are those of its viewer in use (`PDFSession.viewerInUse`), the side last used, so a command that acts on "this
/// page" acts on the side the person is using. A PDF shown once has one viewer, and nothing changes for it.
@MainActor @Observable
final class PDFSessionViewer {
    /// The page PDFKit counts as current in this view.
    var pageIndex = 0
    /// The view showing the PDF here, while there is one.
    weak var view: PDFView?
    /// Where the PDF was shown when this view last went away, so the next view here comes back to the same place.
    @ObservationIgnored var keptPlace: PDFPagePlace?
    /// Set by the view: where it shows the PDF now, once it has a size.
    @ObservationIgnored var livePlace: (@MainActor () -> PDFPagePlace?)?
    /// Where a new picture goes: the middle of what this view shows of its page (`PDFSession.visiblePageCenter`).
    @ObservationIgnored var visiblePageCenter: (() -> (pageIndex: Int, center: CGPoint)?)?
    #if canImport(UIKit)
    /// The view whose Pencil canvases edit the pages here (`PDFSession.inkCanvasProvider`).
    @ObservationIgnored weak var inkCanvasProvider: (any PDFInkCanvasProvider)?
    #endif
    /// The session this viewer shows: a viewer used with another session starts again, where that session's viewer
    /// in use is (`PDFSession.use`).
    @ObservationIgnored weak var shownSession: PDFSession?

    /// Where the PDF is shown here, to open it there again: the view's place, or the one kept when it went away, or
    /// the top of the page it was on. A place is the page at the top edge, which can be the one before `pageIndex`,
    /// the page PDFKit counts as current, across the view's middle.
    func placeToRemember() -> PDFPagePlace {
        if let livePlace = livePlace?() {
            keptPlace = livePlace
            return livePlace
        }
        return keptPlace ?? PDFPagePlace(pageIndex: pageIndex, fractionFromTop: 0)
    }

    /// Starts showing `session` at `place`, with no view yet.
    func begin(showing session: PDFSession, at place: PDFPagePlace?, pageIndex: Int) {
        shownSession = session
        self.pageIndex = pageIndex
        keptPlace = place
        view = nil
        livePlace = nil
        visiblePageCenter = nil
        #if canImport(UIKit)
        inkCanvasProvider = nil
        #endif
    }
}

/// What the session shows is what its viewer in use shows (`PDFSession.use(_:)`).
extension PDFSession {
    /// The page PDFKit counts as current in the view in use.
    var currentPageIndex: Int {
        get { viewerInUse.pageIndex }
        set { viewerInUse.pageIndex = newValue }
    }
    /// Where the PDF was shown when its view last went away, or where it was left before
    /// Graphite quit, so the next view of it comes back to the same place on the page.
    var keptPlace: PDFPagePlace? {
        get { viewerInUse.keptPlace }
        set { viewerInUse.keptPlace = newValue }
    }
    /// Set by the view that shows the PDF: where it is shown now, once it has a size.
    var livePlace: (@MainActor () -> PDFPagePlace?)? {
        get { viewerInUse.livePlace }
        set { viewerInUse.livePlace = newValue }
    }

    /// Where the PDF is shown in the view in use, to open it there again after Graphite quits
    /// (`PDFSessionViewer.placeToRemember`).
    func placeToRemember() -> PDFPagePlace {
        viewerInUse.placeToRemember()
    }
    /// Where a new picture goes: the middle of what the view shows of the current page, in
    /// the page's coordinates. The view keeps it current; nil means the page's middle.
    var visiblePageCenter: (() -> (pageIndex: Int, center: CGPoint)?)? {
        get { viewerInUse.visiblePageCenter }
        set { viewerInUse.visiblePageCenter = newValue }
    }
    /// The PDFKit view in use (`viewerInUse`).
    var pdfView: PDFView? {
        get { viewerInUse.view }
        set { viewerInUse.view = newValue }
    }
    #if canImport(UIKit)
    /// The view whose Pencil canvases edit this PDF's pages now, which applies undone and
    /// redone ink to a page's canvas when it has one.
    var inkCanvasProvider: (any PDFInkCanvasProvider)? {
        get { viewerInUse.inkCanvasProvider }
        set { viewerInUse.inkCanvasProvider = newValue }
    }
    #endif
}

extension PDFSession {
    /// Makes `viewer` show this session from `place`, as when a tab shows a PDF another tab already has open, at a
    /// page a link asked for or where the tab's own view was. It does not become the viewer in use.
    func prepare(_ viewer: PDFSessionViewer, at place: PDFPagePlace) {
        let pageIndex = min(max(place.pageIndex, 0), max(pageCount - 1, 0))
        viewer.begin(showing: self, at: PDFPagePlace(pageIndex: pageIndex, fractionFromTop: place.fractionFromTop), pageIndex: pageIndex)
        viewers.add(viewer)
    }

    /// The viewer whose view is `view`; nil for a view no viewer of this session holds.
    func viewer(showing view: PDFView) -> PDFSessionViewer? {
        viewers.allObjects.first { viewer in viewer.view === view && viewer.shownSession === self }
    }

    /// Every viewer that shows this session now.
    var shownViewers: [PDFSessionViewer] {
        viewers.allObjects.filter { viewer in viewer.shownSession === self }
    }

    /// Records the page PDFKit counts as current in `view`, for that view's viewer. Assigned only when it changes:
    /// every view showing the page would otherwise be redrawn.
    func setCurrentPageIndex(_ pageIndex: Int, shownBy view: PDFView) {
        let viewer = viewer(showing: view) ?? viewerInUse
        if viewer.pageIndex != pageIndex { viewer.pageIndex = pageIndex }
    }

    /// Shows a page in `viewer`'s view: the viewer becomes the one in use, then goes to the page.
    func go(to pageIndex: Int, in viewer: PDFSessionViewer) {
        use(viewer)
        go(to: pageIndex)
    }
}

extension PDFSession {
    /// Lays out and draws again every view of the PDF after pages were added, removed, moved or turned. PDFKit tells
    /// one view of a document of these, the one given the document last: with the PDF on both sides of a split, the
    /// other side kept the pages where they had been and drew the old page in a new page's place. A PDF shown once
    /// has nothing to do here.
    func layOutViewsAgain() {
        let views = shownViewers.compactMap(\.view)
        guard views.count > 1 else { return }
        for view in views {
            view.layoutDocumentView()
            if let documentView = view.documentView { Self.drawAgain(documentView) }
        }
    }

    #if canImport(UIKit)
    private static func drawAgain(_ view: UIView) {
        view.setNeedsDisplay()
        for subview in view.subviews { drawAgain(subview) }
    }
    #else
    private static func drawAgain(_ view: NSView) {
        view.needsDisplay = true
        for subview in view.subviews { drawAgain(subview) }
    }
    #endif
}
