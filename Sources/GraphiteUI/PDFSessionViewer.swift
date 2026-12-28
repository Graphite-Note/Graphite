/**
 * File: PDFSessionViewer.swift
 * ----------------------------
 * Layer: UI
 * Description: One view of an open PDF: the page and place it shows and the PDFKit view showing it, so one PDF can
 *              show on both sides of a split, each side on a page of its own.
 *
 * Authors: Bahey Shalash
 * Version: 0.11
 * Date: 27/12/2026
 */

import Foundation
import Observation
import PDFKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import GraphiteApple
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
    /// Whether the list of pages shows here: beside the pages, or in a sheet in a narrow window.
    var showsPagesList = false
    /// The view showing the PDF here, while there is one.
    weak var view: PDFView? {
        didSet { handLinkedPlaceToView() }
    }
    /// The writing guides this side shows while the PDF's own (`PDFSession.writingGuides`) are those last chosen on the
    /// other side; nil where it shows the PDF's own (`PDFSession.writingGuides(in:)`).
    fileprivate(set) var writingGuidesOfThisSide: WritingGuides?
    /// The zoom of the pages here, as the Zoom menu names it ("142%"), once it has settled; nil before.
    private(set) var zoomTitle: String?

    /// Takes the zoom shown. Assigned only when its percentage changes: the menu would otherwise be made again.
    func zoomDidSettle(at scale: CGFloat) {
        let title = PDFWritingZoom.title(of: scale)
        if zoomTitle != title { zoomTitle = title }
    }
    /// A place a link asked for, shown by the view of its PDF once there is one (`PDFLinkedPlacePresenter`).
    @ObservationIgnored var linkedPlaceRequest: LinkedPlaceRequest?
    /// Where the PDF was shown when this view last went away, so the next view here comes back to the same place.
    @ObservationIgnored var keptPlace: PDFPagePlace?
    /// How far the view was zoomed when it went away: when the PDF, read again, took its place
    /// (`WorkspaceModel.replace(_:with:)`), when another PDF took it (`WorkspaceModel.showAgain`), and on the Mac when its
    /// tab was hidden. The next view here comes back to it once, instead of fitting the width.
    @ObservationIgnored var keptZoom: PDFViewZoom?

    /// The kept zoom, for the view made now, which alone comes back to it.
    func takeKeptZoom() -> PDFViewZoom? {
        defer { keptZoom = nil }
        return keptZoom
    }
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
        showsPagesList = false
        writingGuidesOfThisSide = nil
        keptPlace = place
        keptZoom = nil
        zoomTitle = nil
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
    /// Whether the view in use has drawn none of its pages yet, an empty box on screen: PDFKit draws them in layers of
    /// their own, about 50 ms after the view is first shown, and says nothing of it.
    var hasUndrawnPages: Bool {
        guard let pagesView = pdfView?.documentView else { return true }
        #if os(macOS)
        guard let pages = pagesView.layer else { return true }
        #else
        let pages = pagesView.layer
        #endif
        func hasPicture(_ layer: CALayer) -> Bool { layer.contents != nil || (layer.sublayers ?? []).contains(where: hasPicture) }
        return !hasPicture(pages)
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

    /// The writing guides shown in `viewer`: with the PDF on both sides of a split, each side has its own.
    func writingGuides(in viewer: PDFSessionViewer) -> WritingGuides {
        viewer.writingGuidesOfThisSide ?? writingGuides.chosen
    }

    /// Chooses the guides of `viewer`'s side, which are remembered for the PDF. The other side goes on showing the ones
    /// it shows.
    func chooseWritingGuides(_ guides: WritingGuides, in viewer: PDFSessionViewer) {
        let guidesBefore = writingGuides.chosen
        for otherViewer in shownViewers where otherViewer !== viewer && otherViewer.writingGuidesOfThisSide == nil {
            otherViewer.writingGuidesOfThisSide = guidesBefore
        }
        viewer.writingGuidesOfThisSide = nil
        writingGuides.chosen = guides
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

    /// Shows what an outline entry points to in `viewer`'s view: its page, scrolled to the place on it the entry names,
    /// as a chapter's second section can start low on the page. A bookmark is of its page as a whole.
    func go(to entry: PDFOutlineEntry, in viewer: PDFSessionViewer) {
        guard let pageIndex = entry.pageIndex else { return }
        go(to: pageIndex, in: viewer)
        guard !entry.isBookmark, let page = document.page(at: pageIndex),
              let item = PDFPageManager.outlineItem(at: entry.path, in: document), var place = item.destination?.point else { return }
        // PDFKit gives this value for the parts a destination leaves out, and for all of one that is not `/XYZ`. Without the
        // part that runs down the view, the entry names the page alone.
        if place.x == kPDFDestinationUnspecifiedValue, place.y == kPDFDestinationUnspecifiedValue,
           let placeInFile = PDFOutlineFilePlace.point(ofEntryAt: entry.path, labelled: item.label, on: page, in: document) {
            place = placeInFile
        }
        let isTurnedSideways = page.rotation % 180 != 0
        guard (isTurnedSideways ? place.x : place.y) != kPDFDestinationUnspecifiedValue,
              let shownPoint = PDFLinkedPlace.point(CGPoint(x: place.x == kPDFDestinationUnspecifiedValue ? 0 : place.x,
                                                            y: place.y == kPDFDestinationUnspecifiedValue ? 0 : place.y), on: page) else { return }
        viewer.show(PDFLinkedPlace(page: page, target: .topOfView(shownPoint)), of: self)
    }
}

/// How far a view of a PDF is zoomed: fitted to its width by PDFKit, or at a scale of its own, larger or smaller.
struct PDFViewZoom: Equatable {
    let scaleFactor: CGFloat
    let fitsWidth: Bool

    init(scaleFactor: CGFloat, fitsWidth: Bool) {
        self.scaleFactor = scaleFactor
        self.fitsWidth = fitsWidth
    }

    init(of view: PDFView) {
        self.init(scaleFactor: view.scaleFactor, fitsWidth: view.autoScales)
    }

    /// Zooms `view` so; a scale is kept within the view's limits.
    func apply(to view: PDFView) {
        if fitsWidth {
            if !view.autoScales { view.autoScales = true }
            return
        }
        view.autoScales = false
        view.scaleFactor = min(max(scaleFactor, view.minScaleFactor), view.maxScaleFactor)
    }
}

/// Where a view of a PDF shows it: the page at its top edge, that page's index, and how far down the page the edge is,
/// as a fraction of the page's height as shown.
struct PDFViewPlace {
    let view: PDFView
    let page: PDFPage
    let pageIndex: Int
    let fractionFromTop: CGFloat
}

extension PDFSession {
    /// Where each view of the PDF is, taken before pages are added, removed or moved so `showPagesAgain(at:)` can put
    /// every view back; none for a PDF shown once, which PDFKit keeps right by itself.
    func placesOfViews() -> [PDFViewPlace] {
        let views = shownViewers.compactMap(\.view)
        guard views.count > 1 else { return [] }
        return views.compactMap { view in
            #if canImport(UIKit)
            let topPoint = CGPoint(x: view.bounds.midX, y: view.bounds.minY + 1)
            #else
            let topPoint = CGPoint(x: view.bounds.midX, y: view.isFlipped ? view.bounds.minY + 1 : view.bounds.maxY - 1)
            #endif
            guard let page = view.page(for: topPoint, nearest: true) else { return nil }
            let pageRect = view.convert(page.bounds(for: view.displayBox), from: page)
            guard pageRect.height > 0 else { return nil }
            #if canImport(UIKit)
            let distanceFromTop = topPoint.y - pageRect.minY
            #else
            let distanceFromTop = view.isFlipped ? topPoint.y - pageRect.minY : pageRect.maxY - topPoint.y
            #endif
            return PDFViewPlace(view: view, page: page, pageIndex: document.index(for: page),
                                fractionFromTop: min(max(distanceFromTop / pageRect.height, -0.2), 1))
        }
    }

    /// Shows the pages again in every view after pages were added, removed or moved, each view at the page it showed
    /// (or, for a page removed, the page now at its place). With the PDF on both sides of a split, PDFKit left one
    /// side's page views on the pages as they were, a different side from one change to the next: the side drew a page
    /// deleted on the other side, and pages in their old order. Laying the view out again does not change its page
    /// views; giving it the document again builds them anew.
    func showPagesAgain(at places: [PDFViewPlace]) {
        for place in places {
            let view = place.view
            let scaleFactor = view.scaleFactor
            view.document = nil
            view.document = document
            if !view.autoScales { view.scaleFactor = scaleFactor }
            view.layoutDocumentView()
            let pageStillThere = document.index(for: place.page) != NSNotFound
            guard let page = pageStillThere ? place.page : document.page(at: min(max(place.pageIndex, 0), document.pageCount - 1)) else { continue }
            let pageRect = view.convert(page.bounds(for: view.displayBox), from: page)
            #if canImport(UIKit)
            let topY = pageRect.minY + place.fractionFromTop * pageRect.height
            #else
            let topY = view.isFlipped ? pageRect.minY + place.fractionFromTop * pageRect.height
                                      : pageRect.maxY - place.fractionFromTop * pageRect.height
            #endif
            view.go(to: PDFDestination(page: page, at: view.convert(CGPoint(x: pageRect.minX, y: topY), to: page)))
        }
    }

    /// Lays out and draws again every view of the PDF after pages were turned. PDFKit tells one view of a document of
    /// it, the one given the document last: with the PDF on both sides of a split, the other side kept the page's old
    /// size. A PDF shown once has nothing to do here.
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
