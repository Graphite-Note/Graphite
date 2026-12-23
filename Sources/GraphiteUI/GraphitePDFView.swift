/**
 * File: GraphitePDFView.swift
 * ---------------------------
 * Layer: UI
 * Description: The PDF view's SwiftUI representables on the iPad, the iPhone and the Mac; the views, the canvases and
 *              the coordinator they make have files of their own.
 *
 * Authors: Bahey Shalash
 * Version: 0.66
 * Date: 22/12/2026
 */

import SwiftUI
import PDFKit
import GraphiteCore
import GraphiteApple

#if canImport(UIKit)
import UIKit
import PencilKit

struct GraphitePDFView: UIViewRepresentable {
    let session: PDFSession
    /// The side of the split this view shows the PDF for (`PDFSessionViewer`); nil for the session's viewer in use, as
    /// an embed's only view.
    var viewer: PDFSessionViewer?
    var input: PDFAnnotationInput
    /// Smaller gaps between pages, for the viewer embedded in a note.
    var isEmbedded = false
    /// The page shown first, once the view has its size. Read when the view is made, not
    /// in the body that makes it, so a page turned does not update the pane around it.
    var initialPageIndex: () -> Int? = { nil }
    /// Called when drawing or selecting text begins, so the PDF's side of the split is focused.
    var beginInteraction: (() -> Void)?
    /// Links and quotes offered for selected text; nil where there is no note to link from.
    var linkActions: PDFLinkActions?
    /// Called when an Apple Pencil touches a page while reading: picking up the Pencil
    /// switches to writing, as Apple asks that a Pencil can mark without a mode being chosen
    /// first. Nil where reading stays reading (a protected PDF, an embed).
    var beginWritingWithPencil: (() -> Void)?
    /// Adds a page after the last one, when the pages are pulled up past their end; nil where a pull does nothing, as
    /// while reading.
    var addPageAtEnd: (() -> Void)?
    var readingHighlights: [PDFReadAloudHighlight] = []
    var followsReading = false
    var suspendReadingFollow: (() -> Void)?
    /// Where the word being read is in the window, and the window, so the floating player
    /// keeps out of its way.
    var reportReadingHighlightFrame: ((CGRect?, CGRect?) -> Void)?
    /// Where the Read Aloud pen tapped; nil where the PDF is not read aloud.
    var readAloudPen: ((PDFReadAloudPenTap) -> Void)?
    /// The Read Aloud pen's start and end, shown over their pages.
    var readAloudMarkers: [PDFReadAloudMarker] = []
    /// Where the floating Pencil palette covers the window, or nil, for the floating player.
    var reportPaletteFrame: ((CGRect?) -> Void)?
    /// The note a PDF embedded in a note belongs to, for the lasso's pictures; a PDF pane's
    /// is the note beside it, from `linkActions`.
    var noteDestination: LassoNoteDestination?
    /// Where the view is kept while its tab is hidden, to come back as it was; nil outside a
    /// window, where it goes. An embed's view always goes with its note.
    @Environment(\.hiddenPDFViews) private var hiddenViews
    /// Settings › General › Live Text in Every PDF, read here so a change reaches the PDFs already open.
    @AppStorage(PDFPageAnalysisPreference.key) private var analysesEveryPDF = false

    func makeCoordinator() -> PDFAnnotationCoordinator {
        let viewer = viewer ?? session.viewerInUse
        session.use(viewer)
        if !isEmbedded, let keptCoordinator = hiddenViews?.coordinator(for: viewer, of: session) { return keptCoordinator }
        let coordinator = PDFAnnotationCoordinator(session: session, viewer: viewer, isEmbedded: isEmbedded)
        coordinator.viewGeneration = session.viewGeneration
        return coordinator
    }

    func makeUIView(context: Context) -> GraphitePDFDisplayView {
        // The view of a tab shown again, as it was left: its pages drawn, its canvases with
        // their ink, its zoom and place (HUNT-308).
        if !isEmbedded, let keptView = hiddenViews?.takeView(keptWith: context.coordinator) {
            keptView.removeFromSuperview()
            let viewer = context.coordinator.viewer // In use since `makeCoordinator`.
            context.coordinator.resume()
            // A side that showed another PDF meanwhile began again (`WorkspaceModel.showAgain`): where this view was left, which
            // it still shows, or, with no place kept, at a page a link asked for.
            if viewer.view !== keptView, viewer.keptPlace == nil, let page = session.document.page(at: viewer.pageIndex) { keptView.go(to: page) }
            viewer.keptZoom = nil
            viewer.livePlace = { [weak keptView] in keptView?.pagePlace }
            viewer.view = keptView
            return keptView
        }
        // Before any tile is drawn: PDFKit stops the app letting go of a tile it got no surface for (HUNT-414).
        PDFTileSurfaceReleaseGuard.install()
        // Before pages change: PDFKit's own queue reads the page views while a page is added or removed.
        PDFPageChangeGuard.install()
        // Before a second view gets the PDF: PDFKit reads its drawing settings while they are replaced.
        PDFDrawingSettingsGuard.install()
        let view = GraphitePDFDisplayView()
        view.contentChangeCount = { [weak session] in session?.changeVersion ?? 0 }
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.autoScales = true
        view.pageShadowsEnabled = true
        view.backgroundColor = .secondarySystemBackground
        // A picture placed on a page is drawn from all its pixels at any size: below high
        // quality, a picture made smaller than its pixels shows jagged, pixelated edges.
        view.interpolationQuality = .high
        if isEmbedded {
            let margin = PDFEmbedFitting.pageMargin
            view.pageBreakMargins = UIEdgeInsets(top: margin, left: margin, bottom: margin, right: margin)
        }
        // Off before the document is set, so no page is analysed before its text is known.
        context.coordinator.pageAnalysis = PDFPageAnalysis.make(for: view, showing: session.document, isEmbedded: isEmbedded,
                                                                analysesEveryPDF: analysesEveryPDF)
        // PDFKit asks for page overlays only when it creates page views, so the provider
        // must be in place before the document is.
        view.pageOverlayViewProvider = context.coordinator
        view.document = session.document
        // The place the PDF was left at, when there is one: back from another tab, after a
        // reload, or after Graphite quit. It is the page at the top edge, which can be the
        // one before the page PDFKit counts as current, across the view's middle.
        let viewer = context.coordinator.viewer // In use since `makeCoordinator`.
        let keptPlace = viewer.keptPlace.flatMap { place in place.pageIndex < session.document.pageCount ? place : nil }
        view.pendingInitialPage = (keptPlace?.pageIndex ?? initialPageIndex()).flatMap(session.document.page(at:))
        view.pendingInitialFractionFromTop = keptPlace.map { place in CGFloat(place.fractionFromTop) }
        view.pendingInitialZoom = viewer.takeKeptZoom() // The zoom the PDF was at when it was read again.
        viewer.livePlace = { [weak view] in view?.pagePlace }
        // The system find bar (⌘F, or the toolbar's Find), which PDFKit fills with its
        // matches. A PDF embedded in a note leaves ⌘F to the note.
        view.isFindInteractionEnabled = !isEmbedded
        context.coordinator.attach(to: view)
        context.coordinator.beginInteraction = beginInteraction
        context.coordinator.linkActions = linkActions
        context.coordinator.noteDestination = noteDestination ?? linkActions?.noteDestination
        context.coordinator.beginWritingWithPencil = beginWritingWithPencil
        viewer.view = view
        return view
    }

    func updateUIView(_ view: GraphitePDFDisplayView, context: Context) {
        context.coordinator.hiddenViews = isEmbedded ? nil : hiddenViews
        context.coordinator.pageAnalysis?.update(analysesEveryPDF: analysesEveryPDF)
        context.coordinator.beginInteraction = beginInteraction
        context.coordinator.linkActions = linkActions
        context.coordinator.noteDestination = noteDestination ?? linkActions?.noteDestination
        context.coordinator.beginWritingWithPencil = beginWritingWithPencil
        context.coordinator.readAloudPen = readAloudPen
        view.pullToAddPage.addPage = addPageAtEnd
        context.coordinator.reportPaletteFrame = reportPaletteFrame
        context.coordinator.update(input: input)
        context.coordinator.highlightReading(readingHighlights, followsReading: followsReading, suspendFollowing: suspendReadingFollow,
                                             reportFrame: reportReadingHighlightFrame)
        context.coordinator.showReadAloudMarkers(readAloudMarkers)
    }

    static func dismantleUIView(_ view: GraphitePDFDisplayView, coordinator: PDFAnnotationCoordinator) {
        // A view made for the PDF again comes back here, unless a newer view of it already shows it on this side. A
        // side shows one file at a time: another file opened in the tab is made before this view goes, and this view
        // stays the PDF's newest there (Docs/Memory-and-speed-iPad-todo.md, section 4).
        let viewer = coordinator.viewer
        let sideShowsThisPDF = viewer.shownSession === coordinator.session
        let isNewestView = viewer.view === view || viewer.view == nil || !sideShowsThisPDF
        if isNewestView, sideShowsThisPDF, let place = view.pagePlace { viewer.keptPlace = place }
        // A tab hidden keeps its view, so showing it again builds nothing; a view built again,
        // or one a newer view replaced, goes.
        if isNewestView, !coordinator.isEmbedded, coordinator.session.viewGeneration == coordinator.viewGeneration,
           let hiddenViews = coordinator.hiddenViews {
            hiddenViews.keep(view, coordinator: coordinator)
        } else {
            coordinator.detach()
        }
    }
}

#else
import AppKit

struct GraphitePDFView: NSViewRepresentable {
    let session: PDFSession
    /// The side of the split this view shows the PDF for (`PDFSessionViewer`); nil for the session's viewer in use.
    var viewer: PDFSessionViewer?
    var input: PDFAnnotationInput
    var isEmbedded = false
    var initialPageIndex: () -> Int? = { nil }
    /// Focuses the view's side of the split when the PDF is clicked (`GraphiteMacPDFView.focusSide`).
    var beginInteraction: (() -> Void)?
    var linkActions: PDFLinkActions?
    /// The Mac has no Apple Pencil; accepted so both platforms share one call.
    var beginWritingWithPencil: (() -> Void)?
    /// Pulling past the end adds a page on the iPad and the iPhone; accepted so both platforms share one call.
    var addPageAtEnd: (() -> Void)?
    var readingHighlights: [PDFReadAloudHighlight] = []
    var followsReading = false
    var suspendReadingFollow: (() -> Void)?
    /// Accepted so both platforms share one call; the Mac has no floating player.
    var reportReadingHighlightFrame: ((CGRect?, CGRect?) -> Void)?
    /// The Mac has no Pencil canvases, so no Read Aloud pen; accepted so both platforms share one call.
    var readAloudPen: ((PDFReadAloudPenTap) -> Void)?
    var readAloudMarkers: [PDFReadAloudMarker] = []
    var reportPaletteFrame: ((CGRect?) -> Void)?
    /// The Mac viewer has no lasso; accepted so both platforms share one call.
    var noteDestination: LassoNoteDestination?
    /// Settings › General › Live Text in Every PDF, read here so a change reaches the PDFs already open.
    @AppStorage(PDFPageAnalysisPreference.key) private var analysesEveryPDF = false

    final class Coordinator {
        var pageObserver: PDFViewPageObserver?
        weak var session: PDFSession?
        /// The side this view shows the PDF for.
        let viewer: PDFSessionViewer

        init(viewer: PDFSessionViewer) { self.viewer = viewer }
        var markupInteraction: MacPDFMarkupInteraction?
        /// Draws each page's ink in one layer (`MacPDFPageInkLayers`); nil when PDFKit draws every stroke.
        var pageInkLayers: MacPDFPageInkLayers?
        /// The view's delegate for links to addresses, which opens the vault's sections in Graphite.
        var linkClicks: PDFLinkClicks?
        /// Whether PDFKit analyses the pages shown (`PDFPageAnalysis`); nil in an embedded PDF, which never does.
        var pageAnalysis: PDFPageAnalysis?
    }

    func makeCoordinator() -> Coordinator {
        let viewer = viewer ?? session.viewerInUse
        session.use(viewer)
        return Coordinator(viewer: viewer)
    }

    func makeNSView(context: Context) -> PDFView {
        // Before any tile is drawn: PDFKit stops the app letting go of a tile it got no surface for (HUNT-414).
        PDFTileSurfaceReleaseGuard.install()
        // Before pages change: PDFKit's own queue reads the page views while a page is added or removed.
        PDFPageChangeGuard.install()
        // Before a second view gets the PDF: PDFKit reads its drawing settings while they are replaced.
        PDFDrawingSettingsGuard.install()
        let viewer = context.coordinator.viewer
        let view = GraphiteMacPDFView()
        view.contentChangeCount = { [weak session] in session?.changeVersion ?? 0 }
        view.documentUndoManager = session.undoManager
        // Before the document is shown, so PDFKit never draws the strokes of a page whose layer draws them.
        let pageInkLayers = MacPDFPageInkLayers(session: session, view: view)
        context.coordinator.pageInkLayers = pageInkLayers
        view.pageInkLayers = pageInkLayers
        view.pageOverlayViewProvider = pageInkLayers
        context.coordinator.pageAnalysis = PDFPageAnalysis.make(for: view, showing: session.document, isEmbedded: isEmbedded,
                                                                   analysesEveryPDF: analysesEveryPDF)
        if isEmbedded { view.leavesDroppedFilesToTheNote = true }
        view.document = session.document
        view.autoScales = true
        view.interpolationQuality = .high
        view.displayMode = .singlePageContinuous
        // Back where the PDF was left, as on the iPad: from another tab, or after Graphite
        // quit. The Mac went to the top of the current page at best, before the view had
        // a size, which PDFKit can ignore.
        let keptPlace = viewer.keptPlace.flatMap { place in place.pageIndex < session.document.pageCount ? place : nil }
        view.comeBack(to: keptPlace, orTopOfPage: initialPageIndex(), zoom: viewer.takeKeptZoom())
        viewer.livePlace = { [weak view] in view?.pagePlace }
        context.coordinator.session = session
        context.coordinator.pageObserver = PDFViewPageObserver(session: session, view: view)
        let markupInteraction = MacPDFMarkupInteraction(session: session, view: view)
        context.coordinator.markupInteraction = markupInteraction
        view.markupInteraction = markupInteraction
        viewer.visiblePageCenter = { [weak view] in view?.visiblePageCenter() }
        if !isEmbedded {
            let pictureDrops = MacPDFPictureDropTarget(session: session, view: view)
            pictureDrops.picturesWerePlaced = { [weak view] in view?.markupInteraction?.toolbar?.choose(.pictures) }
            view.pictureDrops = pictureDrops
            view.registerForDraggedTypes(MacPDFPictureDropTarget.pasteboardTypes)
        }
        let linkClicks = PDFLinkClicks(session: session, sectionLinks: linkActions?.sectionLinks)
        context.coordinator.linkClicks = linkClicks
        view.delegate = linkClicks
        viewer.view = view
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        (view as? GraphiteMacPDFView)?.focusSide = beginInteraction
        context.coordinator.pageAnalysis?.update(analysesEveryPDF: analysesEveryPDF)
        context.coordinator.pageObserver?.highlightReading(readingHighlights, followsReading: followsReading, suspendFollowing: suspendReadingFollow)
        if let markupInteraction = context.coordinator.markupInteraction {
            markupInteraction.input = input
            markupInteraction.linkActions = linkActions
            (view as? GraphiteMacPDFView)?.pictureDrops?.sectionLinks = linkActions?.sectionLinks
            context.coordinator.linkClicks?.sectionLinks = linkActions?.sectionLinks
            if markupInteraction.toolbar !== context.environment.pdfMarkupToolbar { markupInteraction.toolbar = context.environment.pdfMarkupToolbar }
        }
    }

    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) {
        let viewer = coordinator.viewer
        // Another PDF opened in the tab has its view made before this one goes, and the viewer is then that PDF's.
        if viewer.view === view || viewer.view == nil, viewer.shownSession === coordinator.session, let view = view as? GraphiteMacPDFView {
            if let place = view.pagePlace { viewer.keptPlace = place }
            // The next view here fits the width unless told the zoom, as after another tab was shown.
            viewer.keptZoom = view.pendingZoom ?? PDFViewZoom(of: view)
        }
        coordinator.pageObserver?.stop()
        coordinator.markupInteraction?.stopObservingSelection()
        coordinator.pageInkLayers?.stop()
        coordinator.pageAnalysis?.stop()
    }
}

#endif
