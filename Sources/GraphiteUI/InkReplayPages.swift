/**
 * File: InkReplayPages.swift
 * --------------------------
 * Layer: UI
 * Description: Shows a replay's writing over the pages of a PDF view: the pages on screen and the ones beside them, following and the choice of a stroke.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import PDFKit
import GraphiteCore
import GraphiteApple

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What shows a page's ink over it, which steps aside while a replay shows the ink itself: the pages' canvases on the iPad
/// (`PDFAnnotationCoordinator`), their ink layers on the Mac (`MacPDFPageInkLayers`).
@MainActor
protocol PDFPageInkHiding: AnyObject {
    /// Hides the page's ink, also in a view of the page made later, or shows it again. The ink itself is not touched.
    func setInkHidden(_ isHidden: Bool, on page: PDFPage)
}

/// The writing of a replay over the pages of one PDF view (`InkReplayDisplay`).
///
/// Only the pages on screen and the one before and after them have pictures; a page's go as it scrolls further away. The
/// ink is read from the snapshot of the file, never from the shown document, and a page's own ink hides only once its
/// pictures show, so ink is never missing. A page without writing from the recording stays as it is.
@MainActor
final class InkReplayPages: NSObject, InkReplayDisplay {
    /// The pictures are drawn again this long after the zoom last changed, not at every step of a pinch.
    private static let redrawDelayAfterZoom = Duration.milliseconds(250)
    /// Following leaves a page where it is while this much of it, or of what fits on screen, is in view.
    private static let sufficientShareInView: CGFloat = 0.4

    private weak var view: PDFView?
    private weak var inkHiding: (any PDFPageInkHiding)?
    /// Holds the file the ink is read from.
    private let snapshot: PDFBaselineSnapshot
    private let recording: InkRecording
    private let actions: InkReplayDisplayActions
    private let reader: InkReplayPageReader
    private let painter = InkReplayPainter()
    private let manualScroll: PDFManualScrollObservation
    private let container = InkReplayContainerView(frame: .zero)
    private let clock: any ApplicationClock
    private var redrawAfterZoom: Task<Void, Never>?
    private var seconds = 0.0
    private var pages: [Int: ReplayedPage] = [:]

    private struct ReplayedPage {
        let page: PDFPage
        /// Reads the page's ink; nil once read.
        var reading: Task<Void, Never>?
        /// Nil while its ink is read, and for a page without writing from the recording.
        var pageView: InkReplayPageView?
    }

    init(view: PDFView, snapshot: PDFBaselineSnapshot, recording: InkRecording, actions: InkReplayDisplayActions,
         clock: any ApplicationClock = LiveApplicationClock()) {
        self.view = view
        self.snapshot = snapshot
        self.recording = recording
        self.actions = actions
        inkHiding = view.pageOverlayViewProvider as? any PDFPageInkHiding
        reader = InkReplayPageReader(fileLocation: snapshot.location)
        self.clock = clock
        manualScroll = PDFManualScrollObservation(view: view)
        super.init()
        manualScroll.scrollBegan = actions.personScrolled
        manualScroll.start()
        container.layoutChanged = { [weak self] in self?.placePages() }
        for name in [Notification.Name.PDFViewVisiblePagesChanged, .PDFViewDisplayModeChanged, .PDFViewDisplayBoxChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(showPagesInView), name: name, object: view)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(zoomChanged), name: .PDFViewScaleChanged, object: view)
        showPagesInView()
    }

    /// The views of the pages being replayed, by their page, which a test asks.
    var shownPageViews: [Int: InkReplayPageView] { pages.compactMapValues(\.pageView) }

    // MARK: InkReplayDisplay

    func show(seconds newSeconds: Double) {
        seconds = newSeconds
        for page in pages.values { page.pageView?.show(seconds: newSeconds) }
    }

    func bringIntoView(pageAt pageIndex: Int) {
        guard let view, let page = view.document?.page(at: pageIndex) else { return }
        let pageFrame = view.convert(page.bounds(for: .cropBox), from: page)
        if view.pageIndicesInView?.contains(pageIndex) == true, Self.isSufficientlyInView(pageFrame: pageFrame, viewBounds: view.bounds) { return }
        view.showTop(of: page)
    }

    /// Whether enough of a page is on screen to see what is written on it.
    static func isSufficientlyInView(pageFrame: CGRect, viewBounds: CGRect) -> Bool {
        let shown = pageFrame.intersection(viewBounds)
        guard !shown.isNull else { return false }
        return shown.height >= min(pageFrame.height, viewBounds.height) * sufficientShareInView
    }

    func stop() {
        NotificationCenter.default.removeObserver(self)
        manualScroll.stop()
        redrawAfterZoom?.cancel()
        for pageIndex in Array(pages.keys) { letGo(ofPageAt: pageIndex) }
        container.removeFromSuperview()
    }

    // MARK: Pages

    @objc private func showPagesInView() {
        guard let view, let document = view.document, let host = view.documentView else { return }
        // PDFKit may lay the view of a page that comes over what is there.
        if container.superview !== host || host.subviews.last !== container {
            container.frame = host.bounds
            host.addSubview(container)
        }
        manualScroll.start()
        guard let indicesInView = view.pageIndicesInView else { return }
        let wantedIndices = max(0, indicesInView.lowerBound - 1)...min(document.pageCount - 1, indicesInView.upperBound + 1)
        for pageIndex in pages.keys where !wantedIndices.contains(pageIndex) { letGo(ofPageAt: pageIndex) }
        for pageIndex in wantedIndices where pages[pageIndex] == nil {
            if let page = document.page(at: pageIndex) { read(page, at: pageIndex) }
        }
        placePages()
    }

    private func read(_ page: PDFPage, at pageIndex: Int) {
        let reading = Task { [weak self, reader, recording] in
            let ink = await reader.ink(ofPageAt: pageIndex, recording: recording)
            guard !Task.isCancelled, let self else { return }
            self.pages[pageIndex]?.reading = nil
            guard let ink, !ink.times.strokeIndicesInWritingOrder.isEmpty else { return }
            let pageView = InkReplayPageView(ink: ink, painter: self.painter, strokeWasChosen: self.actions.strokeWasChosen,
                                             whenShown: { [weak self] in self?.inkHiding?.setInkHidden(true, on: page) })
            self.pages[pageIndex]?.pageView = pageView
            self.container.addSubview(pageView)
            self.place(pageView, over: page)
            pageView.show(seconds: self.seconds, at: self.screenPixelsPerPoint)
        }
        pages[pageIndex] = ReplayedPage(page: page, reading: reading, pageView: nil)
    }

    private func letGo(ofPageAt pageIndex: Int) {
        guard let replayedPage = pages.removeValue(forKey: pageIndex) else { return }
        replayedPage.reading?.cancel()
        guard let pageView = replayedPage.pageView else { return }
        inkHiding?.setInkHidden(false, on: replayedPage.page)
        pageView.stop()
        pageView.removeFromSuperview()
    }

    private func placePages() {
        for page in pages.values { if let pageView = page.pageView { place(pageView, over: page.page) } }
    }

    private func place(_ pageView: InkReplayPageView, over page: PDFPage) {
        guard let view else { return }
        let shownFrame = container.convert(view.convert(page.bounds(for: .cropBox), from: page), from: view)
        pageView.place(at: shownFrame, rotation: ((page.rotation % 360) + 360) % 360)
    }

    private var screenPixelsPerPoint: CGFloat {
        guard let view else { return 1 }
        #if canImport(UIKit)
        let displayScale = view.traitCollection.displayScale
        #else
        let displayScale = view.window?.backingScaleFactor ?? 1
        #endif
        return view.scaleFactor * displayScale
    }

    @objc private func zoomChanged() {
        showPagesInView()
        redrawAfterZoom?.cancel()
        redrawAfterZoom = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.redrawDelayAfterZoom) } catch { return }
            guard let self else { return }
            for page in self.pages.values { page.pageView?.show(seconds: self.seconds, at: self.screenPixelsPerPoint) }
        }
    }
}

/// Holds the pages' pictures in the PDF's scrolling content, so they scroll and zoom with the pages. It takes no touches of
/// its own.
final class InkReplayContainerView: GraphitePlatformView {
    var layoutChanged: (() -> Void)?

    #if canImport(UIKit)
    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityElementsHidden = true
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    override func layoutSubviews() { super.layoutSubviews(); layoutChanged?() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let touchedView = super.hitTest(point, with: event)
        return touchedView === self ? nil : touchedView
    }
    #else
    override var isFlipped: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
        autoresizingMask = [.width, .height]
    }

    override func layout() { super.layout(); layoutChanged?() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let touchedView = super.hitTest(point)
        return touchedView === self ? nil : touchedView
    }
    #endif

    required init?(coder: NSCoder) { nil }
}
